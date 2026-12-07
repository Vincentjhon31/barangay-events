// What the browser running the web build can do about push notifications
// (lib/web_push.dart). The web version reads the page; every other build
// gets the stub, which says "not a browser".
export 'web_env_stub.dart' if (dart.library.js_interop) 'web_env_web.dart';
