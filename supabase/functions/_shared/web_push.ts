// The web part of a push (FCM's `webpush` block), for browsers that joined
// the topics through web-push-register: the web app, and the app added to
// an iPhone's Home Screen. Android ignores it.
//
// [tag] does what Android's notification tag does: a later push with the
// same tag replaces the one showing. [renotify] still alerts when it does
// (each new chat message). [ttlMs]: how long the push service keeps it for
// a browser that's offline.
export function webPushConfig(tag: string, options: { renotify?: boolean; ttlMs?: number } = {}) {
  const headers: Record<string, string> = { Urgency: "high" };
  if (options.ttlMs !== undefined) {
    headers.TTL = String(Math.max(0, Math.round(options.ttlMs / 1000)));
  }
  return {
    headers,
    notification: {
      // Served at the site root by the web build (web/icons/).
      icon: "/icons/Icon-192.png",
      tag,
      ...(options.renotify ? { renotify: true } : {}),
    },
  };
}
