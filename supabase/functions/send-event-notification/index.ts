// Supabase Edge Function: sends a push notification whenever a row is
// inserted into, updated in, or deleted from public.barangay_events.
// Triggered by a Database Webhook (Database > Webhooks in the Supabase
// dashboard) — see the setup steps in README.md's "Push Notifications"
// section. The webhook must be configured to fire on Insert, Update, AND
// Delete (not just Insert) for the update/delete pushes below to ever
// reach this function.
//
// Visibility mirrors the app's own event RLS rules exactly:
//   - event_type = 'public'  -> FCM topic "public-events" (everyone)
//   - event_type = 'shared'  -> FCM topic "group-<group_id>" (that group's members)
//   - event_type = 'calendar' -> FCM topic "public-events" (a superadmin-made
//     calendar like "Sports" is visible to everyone, like a Public event)
//   - event_type = 'personal' or a 'shared' row with no group_id -> no push
//
// UPDATE and DELETE pushes exist so people who already saw an event don't
// silently miss a reschedule/relocation/cancellation — the exact case a
// notification system is for. They're deliberately terser than the
// INSERT message (no "posted by" line) since a reschedule ping doesn't
// need to re-introduce the event the way its original post did.
//
// Needs one secret, set once via (PowerShell):
//   $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes((Get-Content -Raw "path\to\service-account.json")))
//   supabase secrets set "FCM_SERVICE_ACCOUNT_JSON_B64=$b64"
// Base64 on purpose: the raw JSON is nothing but double-quoted text, and
// PowerShell's argument passing to native executables (like this CLI) does
// not reliably preserve embedded double-quotes — the secret silently got
// corrupted the first time this used plain JSON. Base64 has no characters
// a shell could mangle.
// Optionally also WEBHOOK_SECRET (see the auth check below).

import { initializeApp, cert } from "npm:firebase-admin@^13/app";
import { getMessaging } from "npm:firebase-admin@^13/messaging";
import { androidSound, loadSoundSettings } from "../_shared/notification_sounds.ts";
import { webPushConfig } from "../_shared/web_push.ts";

interface BarangayEventRow {
  id: string;
  title: string;
  event_type: "public" | "shared" | "personal" | "calendar";
  group_id: string | null;
  group_name: string | null;
  // Denormalized calendar name for event_type 'calendar' (e.g. "Sports").
  calendar_name?: string | null;
  created_by_name: string | null;
  created_by_department: string | null;
  // An event on several dates is one row per date, all sharing the home
  // row's id here (the home row's own series_id is its own id); null for an
  // ordinary event. See "Events on several dates" in barangay_events.sql.
  series_id?: string | null;
}

interface WebhookPayload {
  type: "INSERT" | "UPDATE" | "DELETE";
  table: string;
  // Supabase's webhook payload only populates `record` for INSERT/UPDATE
  // and `old_record` for UPDATE/DELETE — a DELETE has no `record` at all,
  // so the deleted row's data (title, group, etc.) has to come from
  // `old_record` instead.
  record: BarangayEventRow | null;
  old_record: BarangayEventRow | null;
}

const serviceAccountJsonB64 = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON_B64");
if (!serviceAccountJsonB64) {
  console.error("FCM_SERVICE_ACCOUNT_JSON_B64 secret is not set.");
}

let firebaseApp: ReturnType<typeof initializeApp> | null = null;
if (serviceAccountJsonB64) {
  try {
    const decoded = atob(serviceAccountJsonB64);
    firebaseApp = initializeApp({ credential: cert(JSON.parse(decoded)) });
  } catch (error) {
    console.error("Failed to parse FCM_SERVICE_ACCOUNT_JSON_B64:", error);
  }
}

function resolveTopic(event: BarangayEventRow): string | null {
  if (event.event_type === "public" || event.event_type === "calendar") return "public-events";
  if (event.event_type === "shared" && event.group_id) {
    return `group-${event.group_id}`;
  }
  // 'personal' events, or a malformed 'shared' row with no group — no push.
  return null;
}

// Columns whose change alone isn't worth an "X was updated" push.
// group_name is rewritten on every one of a group's events whenever that
// group is renamed (rename_group in barangay_events.sql) — without this,
// renaming a group with 30 events would send its members 30 pushes.
// calendar_name likewise when a calendar is renamed.
// series_id: a date taking over as home after the old home date was deleted.
const IGNORED_UPDATE_COLUMNS = new Set(["group_name", "calendar_name", "updated_at", "series_id"]);

function hasMeaningfulChange(
  record: BarangayEventRow | null,
  oldRecord: BarangayEventRow | null,
): boolean {
  // No old_record to compare against (unexpected for an UPDATE) — err on
  // the side of notifying, same as before this check existed.
  if (!record || !oldRecord) return true;
  const next = record as unknown as Record<string, unknown>;
  const prev = oldRecord as unknown as Record<string, unknown>;
  const keys = new Set([...Object.keys(next), ...Object.keys(prev)]);
  for (const key of keys) {
    if (IGNORED_UPDATE_COLUMNS.has(key)) continue;
    if (JSON.stringify(next[key]) !== JSON.stringify(prev[key])) return true;
  }
  return false;
}

function buildMessage(
  event: BarangayEventRow,
  changeType: "INSERT" | "UPDATE" | "DELETE",
): { title: string; body: string } {
  const calendarName = event.event_type === "calendar" ? (event.calendar_name?.trim() || "Calendar") : null;

  if (changeType === "UPDATE") {
    return {
      title: event.event_type === "shared"
        ? (event.group_name ?? "Group update")
        : calendarName ? `${calendarName} event updated` : "Event updated",
      body: `"${event.title}" was updated — check the app for the latest details.`,
    };
  }
  if (changeType === "DELETE") {
    return {
      title: event.event_type === "shared"
        ? (event.group_name ?? "Group update")
        : calendarName ? `${calendarName} event cancelled` : "Event cancelled",
      body: `"${event.title}" was cancelled/removed.`,
    };
  }

  // The home date of an event on several dates speaks for all of them.
  const severalDates = event.series_id === event.id ? " (on several dates)" : "";

  if (event.event_type === "shared") {
    return {
      title: event.group_name ?? "Group update",
      body: `New event: ${event.title}${severalDates}`,
    };
  }

  const author = [event.created_by_name, event.created_by_department]
    .filter((part) => part && part.trim().length > 0)
    .join(" • ");

  return {
    title: calendarName ? `New ${calendarName} event` : "New public event",
    body: author ? `${event.title}${severalDates} — posted by ${author}` : `${event.title}${severalDates}`,
  };
}

Deno.serve(async (req) => {
  const webhookSecret = Deno.env.get("WEBHOOK_SECRET");
  if (webhookSecret) {
    const provided = req.headers.get("authorization");
    if (provided !== `Bearer ${webhookSecret}`) {
      return new Response("Unauthorized", { status: 401 });
    }
  }

  if (!firebaseApp) {
    return new Response("Server misconfigured: missing or invalid FCM_SERVICE_ACCOUNT_JSON_B64", {
      status: 500,
    });
  }

  let payload: WebhookPayload;
  try {
    payload = await req.json();
  } catch {
    return new Response("Invalid JSON body", { status: 400 });
  }

  if (payload.table !== "barangay_events") {
    return new Response("Ignored: not a barangay_events change", { status: 200 });
  }

  // DELETE rows have no `record` — the deleted data only ever lives in
  // `old_record`. INSERT/UPDATE always have `record`.
  const event = payload.record ?? payload.old_record;
  if (!event) {
    return new Response("Ignored: no row data in payload", { status: 200 });
  }

  // Only the home date of an event on several dates notifies — otherwise
  // posting, editing, or deleting "all dates" would send one push per date.
  if (event.series_id && event.series_id !== event.id) {
    return new Response("Ignored: another date of an event the home date already covers", { status: 200 });
  }

  if (payload.type === "UPDATE" && !hasMeaningfulChange(payload.record, payload.old_record)) {
    return new Response("Ignored: no user-facing change (e.g. a group rename)", { status: 200 });
  }

  const topic = resolveTopic(event);
  if (!topic) {
    return new Response("Ignored: personal event, no push needed", { status: 200 });
  }

  const { title, body } = buildMessage(event, payload.type);
  // A newly posted event has its own sound; edits and cancellations use
  // the event reminder/update sound (see _shared/notification_sounds.ts).
  const sound = androidSound(await loadSoundSettings(), payload.type === "INSERT" ? "new_event" : "event");

  try {
    await getMessaging(firebaseApp).send({
      topic,
      notification: { title, body },
      data: { eventId: event.id, changeType: payload.type },
      // One tray entry per event: a repeat delivery (or a later
      // update/cancellation push) replaces it instead of stacking.
      // The superadmin's sound for this kind of push, through its own
      // channel; an app without that channel yet falls back to its
      // default one.
      android: {
        priority: "high",
        notification: { tag: `event-${event.id}`, ...sound },
      },
      webpush: webPushConfig(`event-${event.id}`),
    });
  } catch (error) {
    console.error("FCM send failed:", error);
    return new Response(`FCM send failed: ${error}`, { status: 502 });
  }

  return new Response("OK", { status: 200 });
});
