// Supabase Edge Function: puts a browser's push token in the same FCM topics
// the Android app joins by itself, so the existing push functions
// (send-event-notification, send-chat-notification, send-event-reminders,
// send-signup-notification) reach the web app too, the app added to an
// iPhone's Home Screen included. Called by lib/web_push.dart.
//
//   POST { action: "register", token }   signed in: joins public-events,
//       user-<uid> and group-<id> for each of the account's groups, and
//       leaves any topic the token was in that it no longer belongs to.
//       The account comes from the sign-in and the groups from the
//       database, never from the request.
//   POST { action: "unregister", token } on sign-out: leaves every topic
//       and forgets the token. Needs no sign-in (the session is already
//       gone); whoever holds a token can only stop pushes to that browser.
//
// Deploy with --no-verify-jwt, because "unregister" runs signed out:
//   supabase functions deploy web-push-register --use-api --no-verify-jwt
// It reuses the FCM_SERVICE_ACCOUNT_JSON_B64 secret the other push
// functions use. Table: public.web_push_tokens (barangay_events.sql).

import { createClient } from "npm:@supabase/supabase-js@2";
import { initializeApp, cert } from "npm:firebase-admin@^13/app";
import { getMessaging } from "npm:firebase-admin@^13/messaging";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function response(body: BodyInit | null, init?: ResponseInit) {
  return new Response(body, {
    ...init,
    headers: { ...corsHeaders, ...(init?.headers ?? {}) },
  });
}

const supabaseUrl = Deno.env.get("SUPABASE_URL");
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const anonKey = Deno.env.get("SUPABASE_ANON_KEY");

let firebaseApp: ReturnType<typeof initializeApp> | null = null;
const serviceAccountJsonB64 = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON_B64");
if (serviceAccountJsonB64) {
  try {
    firebaseApp = initializeApp({ credential: cert(JSON.parse(atob(serviceAccountJsonB64))) });
  } catch (error) {
    console.error("Failed to parse FCM_SERVICE_ACCOUNT_JSON_B64:", error);
  }
} else {
  console.error("FCM_SERVICE_ACCOUNT_JSON_B64 secret is not set.");
}

// FCM's answer for a token that no longer exists (the person cleared the
// site's data, or removed the app from the Home Screen).
const DEAD_TOKEN_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

class DeadTokenError extends Error {}

async function changeTopic(token: string, topic: string, join: boolean) {
  const messaging = getMessaging(firebaseApp!);
  const result = join
    ? await messaging.subscribeToTopic(token, topic)
    : await messaging.unsubscribeFromTopic(token, topic);
  const failure = result.errors[0]?.error;
  if (!failure) return;
  if (DEAD_TOKEN_CODES.has(failure.code)) throw new DeadTokenError(failure.code);
  throw new Error(`${join ? "subscribe" : "unsubscribe"} ${topic}: ${failure.code} ${failure.message}`);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return response(null, { status: 204 });
  if (req.method !== "POST") return response("Method not allowed", { status: 405 });
  if (!supabaseUrl || !serviceRoleKey || !anonKey || !firebaseApp) {
    return response("Server misconfigured", { status: 500 });
  }

  let body: { action?: unknown; token?: unknown };
  try {
    body = await req.json();
  } catch {
    return response("Bad request", { status: 400 });
  }
  const { action, token } = body;
  if (typeof token !== "string" || token.length < 20 || token.length > 4096 || /\s/.test(token)) {
    return response("Bad token", { status: 400 });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);
  const { data: existing, error: readError } = await admin
    .from("web_push_tokens")
    .select("user_id, topics")
    .eq("token", token)
    .maybeSingle();
  if (readError) {
    console.error("Reading web_push_tokens failed:", readError);
    return response("Database error", { status: 500 });
  }
  const previousTopics: string[] = existing?.topics ?? [];

  if (action === "unregister") {
    for (const topic of previousTopics) {
      try {
        await changeTopic(token, topic, false);
      } catch (error) {
        if (error instanceof DeadTokenError) break;
        console.error(error);
      }
    }
    await admin.from("web_push_tokens").delete().eq("token", token);
    return response("OK", { status: 200 });
  }

  if (action !== "register") return response("Unknown action", { status: 400 });

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return response("Unauthorized", { status: 401 });
  const caller = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: authHeader } } });
  const { data: userData, error: userError } = await caller.auth.getUser();
  if (userError || !userData.user) return response("Unauthorized", { status: 401 });
  const userId = userData.user.id;

  const { data: memberships, error: groupsError } = await admin
    .from("group_members")
    .select("group_id")
    .eq("user_id", userId);
  if (groupsError) {
    console.error("Reading group_members failed:", groupsError);
    return response("Database error", { status: 500 });
  }

  // The same topics the Android app joins (lib/push_notifications.dart),
  // except app-updates: the web is always the latest version.
  const topics = [
    "public-events",
    `user-${userId}`,
    ...(memberships ?? []).map((row) => `group-${row.group_id}`),
  ];

  try {
    // Leave first: a browser handed from one account to another must not
    // keep getting the old account's reminders and chats.
    for (const topic of previousTopics.filter((t) => !topics.includes(t))) {
      await changeTopic(token, topic, false);
    }
    // Joining again is harmless and repairs a subscription FCM lost.
    for (const topic of topics) {
      await changeTopic(token, topic, true);
    }
  } catch (error) {
    if (error instanceof DeadTokenError) {
      await admin.from("web_push_tokens").delete().eq("token", token);
      return response("Token no longer valid", { status: 410 });
    }
    console.error("Topic change failed:", error);
    return response("Push service error", { status: 502 });
  }

  const { error: writeError } = await admin.from("web_push_tokens").upsert({
    token,
    user_id: userId,
    topics,
    user_agent: req.headers.get("User-Agent")?.slice(0, 300) ?? null,
    updated_at: new Date().toISOString(),
  });
  if (writeError) {
    console.error("Writing web_push_tokens failed:", writeError);
    return response("Database error", { status: 500 });
  }
  return response("OK", { status: 200 });
});
