/// True on an iPhone or iPad.
bool isIosBrowser() => false;

/// True when the page runs as an app added to the Home Screen (or an
/// installed desktop app), not in a browser tab.
bool isRunningStandalone() => false;

/// A notification tap that started the app: (push type, event id), read
/// once from the address and removed from it. Null when there was none.
(String, String)? takeLaunchNotificationTap() => null;

/// Calls [onTap] with (push type, event id) whenever a notification is
/// tapped while the app is already open (web/firebase-messaging-sw.js).
void listenForNotificationTaps(void Function(String pushType, String eventId) onTap) {}
