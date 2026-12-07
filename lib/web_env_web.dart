import 'dart:js_interop';
import 'dart:js_interop_unsafe';

JSObject get _navigator => globalContext['navigator'] as JSObject;

/// True on an iPhone or iPad. iPadOS Safari reports itself as a Mac, so a
/// "Mac" with a touch screen counts as an iPad.
bool isIosBrowser() {
  final agent = (_navigator['userAgent'] as JSString?)?.toDart ?? '';
  if (RegExp(r'iPhone|iPad|iPod').hasMatch(agent)) return true;
  final platform = (_navigator['platform'] as JSString?)?.toDart ?? '';
  final touchPoints = (_navigator['maxTouchPoints'] as JSNumber?)?.toDartInt ?? 0;
  return platform == 'MacIntel' && touchPoints > 1;
}

/// True when the page runs as an app added to the Home Screen (or an
/// installed desktop app), not in a browser tab. iOS only allows web push
/// there.
bool isRunningStandalone() {
  final query = globalContext.callMethod<JSObject>('matchMedia'.toJS, '(display-mode: standalone)'.toJS);
  if ((query['matches'] as JSBoolean?)?.toDart ?? false) return true;
  // Older iOS versions only report it here.
  return (_navigator['standalone'] as JSBoolean?)?.toDart ?? false;
}

/// A notification tap that started the app: (push type, event id), read
/// once from the address (web/firebase-messaging-sw.js puts it there) and
/// removed from it, so a reload doesn't open it again. Null when there was
/// none.
(String, String)? takeLaunchNotificationTap() {
  final params = Uri.base.queryParameters;
  final eventId = params['eventId'];
  if (eventId == null || eventId.isEmpty) return null;
  final cleaned = Uri.base.replace(
    queryParameters: Map.of(params)
      ..remove('eventId')
      ..remove('pushType'),
  );
  var address = cleaned.toString();
  if (cleaned.queryParameters.isEmpty) address = address.replaceFirst('?', '');
  final history = globalContext['history'] as JSObject;
  history.callMethod<JSAny?>('replaceState'.toJS, null, ''.toJS, address.toJS);
  return (params['pushType'] ?? '', eventId);
}

bool _listeningForTaps = false;

/// Calls [onTap] with (push type, event id) whenever a notification is
/// tapped while the app is already open (web/firebase-messaging-sw.js posts
/// it here).
void listenForNotificationTaps(void Function(String pushType, String eventId) onTap) {
  final container = _navigator['serviceWorker'] as JSObject?;
  if (container == null || _listeningForTaps) return;
  _listeningForTaps = true;
  void handle(JSObject event) {
    final data = event['data'];
    if (data == null || !data.isA<JSObject>()) return;
    final message = data as JSObject;
    if ((message['source'] as JSString?)?.toDart != 'ebongabong-push-tap') return;
    final eventId = (message['eventId'] as JSString?)?.toDart ?? '';
    if (eventId.isEmpty) return;
    onTap((message['pushType'] as JSString?)?.toDart ?? '', eventId);
  }

  container.callMethod<JSAny?>('addEventListener'.toJS, 'message'.toJS, handle.toJS);
  // Messages from a service worker wait in a queue until the page says
  // it's ready for them.
  container.callMethod<JSAny?>('startMessages'.toJS);
}
