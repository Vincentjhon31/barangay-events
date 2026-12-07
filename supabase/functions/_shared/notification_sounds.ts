// Which notification sound (and so which Android channel) each kind of push
// uses. The superadmin picks them in the portal (System -> Notification
// sounds); the choice is stored in app_settings 'notification_sounds' and
// read here through the get_notification_sounds RPC.
//
// Keep in step with lib/notification_sounds.dart (the app builds the very
// same channel ids) and the SOUND_LIBRARY list in docs/lgu-admin/index.html.
//
// Android fixes a channel's sound when the channel is created, so every
// sound gets its own channel: "ns_<kind>_<sound>". A phone that hasn't
// opened the app since the sound changed doesn't have that channel yet;
// Android then uses the app's default channel (the current sound), so a
// push is never lost over this.

export type SoundKind = "new_event" | "event" | "chat";

/** Sounds built into the app (android/app/src/main/res/raw, assets/sounds). */
export const BUILTIN_SOUNDS = [
  "in_app_notify",
  "snd_new_event_marimba",
  "snd_new_event_glockenspiel",
  "snd_new_event_kulintang",
  "snd_event_soft_bell",
  "snd_event_double_chime",
  "snd_event_bamboo",
  "snd_chat_bubble",
  "snd_chat_wood_tap",
] as const;

export const DEFAULT_SOUNDS: Record<SoundKind, string> = {
  new_event: "in_app_notify",
  event: "snd_event_double_chime",
  chat: "snd_chat_bubble",
};

/** Uploaded sounds: "custom:<file>" in the notification-sounds bucket. */
const CUSTOM_PATTERN = /^custom:([a-z0-9][a-z0-9-]{5,62})\.wav$/;

/** The setting for one kind, or the default when it's missing or invalid. */
export function soundFor(settings: unknown, kind: SoundKind): string {
  const value = settings && typeof settings === "object" ? (settings as Record<string, unknown>)[kind] : undefined;
  if (typeof value === "string" && ((BUILTIN_SOUNDS as readonly string[]).includes(value) || CUSTOM_PATTERN.test(value))) {
    return value;
  }
  return DEFAULT_SOUNDS[kind];
}

/** The Android channel id for [sound] used as [kind]'s sound. */
export function channelIdFor(kind: SoundKind, sound: string): string {
  const custom = CUSTOM_PATTERN.exec(sound);
  return custom ? `ns_${kind}_c_${custom[1].replace(/-/g, "")}` : `ns_${kind}_${sound}`;
}

/**
 * The `android.notification` fields for a push of [kind]: its channel, and
 * `sound` for Android 7 and older (no channels there; it can only name a
 * built-in sound, so an uploaded one falls back to the app's own).
 */
export function androidSound(settings: unknown, kind: SoundKind): { channelId: string; sound: string } {
  const sound = soundFor(settings, kind);
  return {
    channelId: channelIdFor(kind, sound),
    sound: sound.startsWith("custom:") ? "in_app_notify" : sound,
  };
}

let cached: { at: number; value: unknown } | null = null;
const CACHE_MS = 60_000;

/**
 * The superadmin's sound settings, cached for a minute per function
 * instance. Any failure gives `null` (every kind then uses its default):
 * a push should never fail because the setting couldn't be read.
 */
export async function loadSoundSettings(): Promise<unknown> {
  if (cached && Date.now() - cached.at < CACHE_MS) return cached.value;
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key) return null;
  try {
    const response = await fetch(`${url}/rest/v1/rpc/get_notification_sounds`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: "{}",
      signal: AbortSignal.timeout(3000),
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const value = await response.json();
    cached = { at: Date.now(), value };
    return value;
  } catch (error) {
    console.error("Could not read notification sound settings; using defaults:", error);
    return null;
  }
}
