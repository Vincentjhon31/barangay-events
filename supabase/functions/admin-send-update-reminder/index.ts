// Supabase Edge Function: the superadmin reminds people whose phone app is
// out of date to update it, from the portal's Users page (see the "Which app
// and version each person uses" block in supabase/barangay_events.sql).
// Each person gets a push on their own user-<uid> FCM topic. It is the same
// `app_update` push the release sends, so an open app refreshes its Update
// banner and a tap opens the app, which offers the update.
//
// Push only reaches the Android app; the Windows app and the website check
// for updates themselves each time they open.
//
// Deployed with the DEFAULT jwt verification on, like admin-reset-password
// (do NOT pass --no-verify-jwt):
//   supabase functions deploy admin-send-update-reminder --use-api
// Reuses the FCM_SERVICE_ACCOUNT_JSON_B64 secret; nothing new to set up.

import { createClient } from "npm:@supabase/supabase-js@2";
import { initializeApp, cert } from "npm:firebase-admin@^13/app";
import { getMessaging, type Message } from "npm:firebase-admin@^13/messaging";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function response(body: BodyInit | null, init?: ResponseInit) {
  return new Response(body, { ...init, headers: { ...corsHeaders, ...(init?.headers ?? {}) } });
}

// The download page's newest versions (written by the release workflow).
const LATEST_URL = "https://calendar.bongabong.gov.ph/download/latest.json";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// FCM sendEach takes at most 500 messages.
const MAX_PEOPLE = 500;

const supabaseUrl = Deno.env.get("SUPABASE_URL");
const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
const serviceAccountJsonB64 = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON_B64");

let firebaseApp: ReturnType<typeof initializeApp> | null = null;
if (serviceAccountJsonB64) {
  try {
    firebaseApp = initializeApp(
      { credential: cert(JSON.parse(atob(serviceAccountJsonB64))) },
      "admin-send-update-reminder",
    );
  } catch (error) {
    console.error("Failed to parse FCM_SERVICE_ACCOUNT_JSON_B64:", error);
  }
}

async function latestAndroidVersion(): Promise<string | null> {
  try {
    const res = await fetch(LATEST_URL, { headers: { "Cache-Control": "no-cache" } });
    if (!res.ok) return null;
    const version = (await res.json())?.android?.version;
    return typeof version === "string" && /^\d+\.\d+\.\d+$/.test(version) ? version : null;
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return response(null, { status: 204 });
  if (!supabaseUrl || !anonKey) {
    return response("Server misconfigured: missing Supabase env vars", { status: 500 });
  }
  if (!firebaseApp) {
    return response("Server misconfigured: missing or invalid FCM_SERVICE_ACCOUNT_JSON_B64", { status: 500 });
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return response("Unauthorized", { status: 401 });
  const callerClient = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: authHeader } } });
  const { data: userData, error: userError } = await callerClient.auth.getUser();
  if (userError || !userData.user) return response("Unauthorized", { status: 401 });
  const { data: callerProfile, error: profileError } = await callerClient
    .from("profiles").select("role").eq("id", userData.user.id).maybeSingle();
  if (profileError) return response(`Could not verify caller: ${profileError.message}`, { status: 500 });
  if (!callerProfile || callerProfile.role !== "superadmin") {
    return response("Only a superadmin can send update reminders", { status: 403 });
  }

  let body: { userIds?: unknown };
  try {
    body = await req.json();
  } catch {
    return response("Invalid JSON body", { status: 400 });
  }
  const userIds = Array.isArray(body.userIds)
    ? [...new Set(body.userIds.filter((id): id is string => typeof id === "string" && UUID.test(id)))]
    : [];
  if (userIds.length === 0 || userIds.length > MAX_PEOPLE) {
    return response(`Send between 1 and ${MAX_PEOPLE} people`, { status: 400 });
  }

  const version = await latestAndroidVersion();
  const messages: Message[] = userIds.map((id) => ({
    topic: `user-${id}`,
    notification: {
      title: "Please update the app",
      body: version
        ? `Version ${version} is ready. Open the app and tap Update to get it.`
        : "A new version is ready. Open the app and tap Update to get it.",
    },
    data: { type: "app_update", version: version ?? "" },
    android: {
      priority: "high",
      notification: { channelId: "event_updates_v2", sound: "in_app_notify", tag: "app-update-reminder" },
    },
  }));

  try {
    const result = await getMessaging(firebaseApp).sendEach(messages);
    result.responses.forEach((r, i) => {
      if (!r.success) console.error(`FCM send to user-${userIds[i]} failed:`, r.error);
    });
    return response(JSON.stringify({ sent: result.successCount, failed: result.failureCount, version }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (error) {
    console.error("FCM send failed:", error);
    return response(`FCM send failed: ${error}`, { status: 502 });
  }
});
