// Shows push notifications while the web app is closed or in the background
// (Android Chrome, desktop browsers, and iPhones/iPads on iOS 16.4+ where the
// app was added to the Home Screen). Firebase's web SDK registers this file
// itself when lib/web_push.dart asks for a push token; it must stay at the
// site root under this exact name.
//
// The pushes come from the same Supabase functions that reach the Android
// app (send-event-notification, send-chat-notification,
// send-event-reminders); web tokens join the same FCM topics through the
// web-push-register function.

// Tapping a notification. Registered BEFORE Firebase's scripts load: Firebase
// adds its own click handler, which only opens a link the message names (ours
// name none), and listeners run in the order they were added, so this one
// runs first and stops Firebase's.
self.addEventListener('notificationclick', (event) => {
  const message = event.notification.data && event.notification.data.FCM_MSG;
  if (!message) return;
  event.stopImmediatePropagation();
  event.notification.close();
  const data = message.data || {};
  event.waitUntil(openApp({ pushType: data.type || '', eventId: data.eventId || '' }));
});

async function openApp(tap) {
  // New sign-ups go to the superadmin portal, as on Android (fixed address,
  // never taken from the message).
  if (tap.pushType === 'new_signup') {
    await clients.openWindow('https://calendar.bongabong.gov.ph/lgu-admin/#users/new');
    return;
  }
  const windows = await clients.matchAll({ type: 'window', includeUncontrolled: true });
  const open = windows.find((client) => new URL(client.url).pathname.startsWith('/app/'));
  if (open) {
    // Already running: bring it forward and let it open the event or chat
    // (lib/web_env_web.dart listens for this).
    await open.focus();
    open.postMessage({ source: 'ebongabong-push-tap', ...tap });
    return;
  }
  // Not running: start it, passing the tap in the address; the app reads it
  // once and removes it.
  const url = new URL('/app/', self.location.origin);
  if (tap.eventId) {
    url.searchParams.set('pushType', tap.pushType);
    url.searchParams.set('eventId', tap.eventId);
  }
  await clients.openWindow(url.href);
}

// Keep this version in step with the Firebase JS SDK the app loads
// (firebase_core_web's supportedFirebaseJsSdkVersion), and the settings in
// step with lib/firebase_options.dart.
importScripts('https://www.gstatic.com/firebasejs/12.15.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/12.15.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyAzxr_QQZqUHDWKKRz-3ZV_WXiOMe8jw_E',
  authDomain: 'ecalendar-74b22.firebaseapp.com',
  projectId: 'ecalendar-74b22',
  storageBucket: 'ecalendar-74b22.firebasestorage.app',
  messagingSenderId: '321299809747',
  appId: '1:321299809747:web:bd1ff5e1b0bfad31b69b26',
});

// Every push the functions send has a notification block, which Firebase
// shows by itself while the app isn't on screen; nothing else is needed.
firebase.messaging();
