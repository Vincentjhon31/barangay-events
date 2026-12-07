// File access for downloaded notification sounds (lib/notification_sounds.dart):
// dart:io on Android/Windows; the web build has no notification sounds, so
// its stubs report no files — same pattern as offline_store.dart.
export 'sound_files_web.dart' if (dart.library.io) 'sound_files_io.dart';
