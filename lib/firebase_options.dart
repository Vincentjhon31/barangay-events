// Firebase settings for builds that have no native config file.
//
// Android reads android/app/google-services.json at build time, so it needs
// nothing here. The web build has no such file, so its settings live in
// this file: the "eCalendar Web" app of Firebase project ecalendar-74b22
// (from `npx -y firebase-tools@latest apps:sdkconfig WEB
// 1:321299809747:web:bd1ff5e1b0bfad31b69b26 --project ecalendar-74b22`).
//
// None of these values is a secret: they are served to every browser that
// opens the site. Keep web/firebase-messaging-sw.js in step with them.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;

class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  /// The options to pass to `Firebase.initializeApp`, or null where the
  /// platform reads its own config file (Android).
  static FirebaseOptions? get currentPlatform => kIsWeb ? web : null;

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAzxr_QQZqUHDWKKRz-3ZV_WXiOMe8jw_E',
    appId: '1:321299809747:web:bd1ff5e1b0bfad31b69b26',
    messagingSenderId: '321299809747',
    projectId: 'ecalendar-74b22',
    authDomain: 'ecalendar-74b22.firebaseapp.com',
    storageBucket: 'ecalendar-74b22.firebasestorage.app',
    measurementId: 'G-CCHC59ZD7T',
  );
}
