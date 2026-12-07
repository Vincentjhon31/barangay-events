import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'sound_files.dart' as io;

/// Notification sounds, one per kind of push, chosen by the superadmin in
/// the portal (System -> Notification sounds) and stored in app_settings
/// 'notification_sounds' (read through the get_notification_sounds RPC).
///
/// Keep in step with supabase/functions/_shared/notification_sounds.ts,
/// which builds the very same channel ids for the pushes it sends, and
/// with SOUND_LIBRARY in docs/lgu-admin/index.html.
///
/// Android fixes a channel's sound once the channel exists, so each sound
/// gets its own channel, "ns_<kind>_<sound>", and a change of sound means a
/// new channel (the old one is deleted). Until this app has made the new
/// channel, Android shows such a push in the default channel instead.
enum NotificationSoundKind {
  newEvent('new_event', 'New events', 'Newly posted public, calendar, and group events.'),
  event('event', 'Event reminders and updates', 'Reminders, changes, and cancellations of events you follow.'),
  chat('chat', 'Event chat', 'New messages in the chats of events you posted, joined in, or belong to the group of.');

  const NotificationSoundKind(this.key, this.channelName, this.channelDescription);

  /// The kind's key in the setting and in the push functions.
  final String key;

  /// What Android's notification settings call this kind's channel.
  final String channelName;
  final String channelDescription;
}

/// Sounds built into the app: android/app/src/main/res/raw/<id> (what
/// Android plays) and assets/sounds/<id> (the same files, which the portal
/// plays from the web build so the superadmin can listen first).
const List<String> builtinNotificationSounds = [
  'in_app_notify',
  'snd_new_event_marimba',
  'snd_new_event_glockenspiel',
  'snd_new_event_kulintang',
  'snd_event_soft_bell',
  'snd_event_double_chime',
  'snd_event_bamboo',
  'snd_chat_bubble',
  'snd_chat_wood_tap',
];

/// Each kind's sound when the superadmin hasn't chosen one.
const Map<NotificationSoundKind, String> defaultNotificationSounds = {
  NotificationSoundKind.newEvent: 'in_app_notify',
  NotificationSoundKind.event: 'snd_event_double_chime',
  NotificationSoundKind.chat: 'snd_chat_bubble',
};

/// The public bucket uploaded sounds live in (see the SQL block
/// "Notification sounds").
const String notificationSoundsBucketUrl =
    'https://xuxnoydakqembrytdbyz.supabase.co/storage/v1/object/public/notification-sounds';

final RegExp _customSound = RegExp(r'^custom:([a-z0-9][a-z0-9-]{5,62})\.wav$');

/// The file name of an uploaded sound ("custom:<file>.wav"), or null for
/// a built-in one.
String? customSoundFileName(String sound) {
  final match = _customSound.firstMatch(sound);
  return match == null ? null : '${match.group(1)}.wav';
}

/// The Android channel id for [sound] used as [kind]'s sound. Must match
/// channelIdFor in supabase/functions/_shared/notification_sounds.ts.
String notificationChannelIdFor(NotificationSoundKind kind, String sound) {
  final custom = _customSound.firstMatch(sound);
  return custom == null
      ? 'ns_${kind.key}_$sound'
      : 'ns_${kind.key}_c_${custom.group(1)!.replaceAll('-', '')}';
}

/// Which sound each kind uses. Anything missing or unrecognised falls back
/// to that kind's default, so a bad setting can never leave a kind silent.
class NotificationSoundSettings {
  const NotificationSoundSettings._(this._sounds);

  static const NotificationSoundSettings defaults = NotificationSoundSettings._(defaultNotificationSounds);

  factory NotificationSoundSettings.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return NotificationSoundSettings._({
      for (final kind in NotificationSoundKind.values) kind: _valid(map[kind.key]) ?? defaultNotificationSounds[kind]!,
    });
  }

  static String? _valid(Object? value) {
    if (value is! String) return null;
    return builtinNotificationSounds.contains(value) || _customSound.hasMatch(value) ? value : null;
  }

  final Map<NotificationSoundKind, String> _sounds;

  String soundFor(NotificationSoundKind kind) => _sounds[kind]!;

  Map<String, String> toJson() => {for (final kind in NotificationSoundKind.values) kind.key: soundFor(kind)};
}

/// The Android side [NotificationSoundManager] needs; a seam for tests.
abstract class NotificationChannelApi {
  Future<void> create(AndroidNotificationChannel channel);
  Future<void> delete(String channelId);
  Future<List<String>> listIds();

  /// Where uploaded sounds are kept (a folder Android's FileProvider shares).
  Future<String> soundsDirectory();

  /// A content:// address for the sound file at [path] that Android's
  /// notification system can play.
  Future<String> contentUriFor(String path);
}

/// The real [NotificationChannelApi]: flutter_local_notifications plus the
/// app's own "ebongabong/notification_sound" channel (MainActivity.kt).
class PluginNotificationChannelApi implements NotificationChannelApi {
  PluginNotificationChannelApi(this._android);

  final AndroidFlutterLocalNotificationsPlugin _android;
  static const MethodChannel _native = MethodChannel('ebongabong/notification_sound');

  @override
  Future<void> create(AndroidNotificationChannel channel) => _android.createNotificationChannel(channel);

  @override
  Future<void> delete(String channelId) => _android.deleteNotificationChannel(channelId: channelId);

  @override
  Future<List<String>> listIds() async =>
      [for (final channel in await _android.getNotificationChannels() ?? const <AndroidNotificationChannel>[]) channel.id];

  @override
  Future<String> soundsDirectory() async => (await _native.invokeMethod<String>('soundsDirectory'))!;

  @override
  Future<String> contentUriFor(String path) async =>
      (await _native.invokeMethod<String>('contentUri', {'path': path}))!;
}

/// Keeps this phone's notification channels matching the superadmin's
/// sound settings: makes each kind's channel (downloading an uploaded sound
/// first), and removes channels and files for sounds no longer in use.
class NotificationSoundManager {
  NotificationSoundManager({
    required this.fetchSettings,
    Future<Uint8List> Function(Uri url)? download,
    Future<SharedPreferences> Function()? preferences,
  })  : _download = download ?? _httpDownload,
        _preferences = preferences ?? SharedPreferences.getInstance;

  /// Reads the setting (the get_notification_sounds RPC).
  final Future<Object?> Function() fetchSettings;
  final Future<Uint8List> Function(Uri url) _download;
  final Future<SharedPreferences> Function() _preferences;

  static const _cacheKey = 'notification_sounds_v1';
  static const _maxSoundBytes = 600 * 1024;

  final Map<NotificationSoundKind, AndroidNotificationChannel> _active = {};
  Future<void>? _running;

  /// The channel to show [kind]'s notifications in, once [sync] made it.
  AndroidNotificationChannel? channelFor(NotificationSoundKind kind) => _active[kind];

  /// Brings the channels up to date. Overlapping calls share one run.
  Future<void> sync(NotificationChannelApi api) => _running ??= _sync(api).whenComplete(() => _running = null);

  Future<void> _sync(NotificationChannelApi api) async {
    final settings = await _loadSettings();
    final keep = <String>{};
    final keepPrefixes = <String>{};
    final keepFiles = <String>{};

    for (final kind in NotificationSoundKind.values) {
      final sound = settings.soundFor(kind);
      final id = notificationChannelIdFor(kind, sound);
      final AndroidNotificationSound androidSound;
      final file = customSoundFileName(sound);
      if (file == null) {
        androidSound = RawResourceAndroidNotificationSound(sound);
      } else {
        keepFiles.add(file);
        try {
          androidSound = UriAndroidNotificationSound(await _ensureDownloaded(api, file));
        } catch (_) {
          // Offline, or the file is gone: leave this kind's channels as
          // they are and try again next time.
          keepPrefixes.add('ns_${kind.key}_');
          continue;
        }
      }
      final channel = AndroidNotificationChannel(
        id,
        kind.channelName,
        description: kind.channelDescription,
        importance: Importance.high,
        sound: androidSound,
      );
      await api.create(channel);
      _active[kind] = channel;
      keep.add(id);
    }

    for (final id in await api.listIds()) {
      if (!id.startsWith('ns_') || keep.contains(id)) continue;
      if (keepPrefixes.any(id.startsWith)) continue;
      await api.delete(id);
    }
    await _removeUnusedFiles(api, keepFiles);
  }

  /// The setting from the server, else the last one seen (offline start),
  /// else the defaults.
  Future<NotificationSoundSettings> _loadSettings() async {
    final prefs = await _preferences();
    try {
      final fetched = await fetchSettings().timeout(const Duration(seconds: 8));
      final settings = NotificationSoundSettings.fromJson(fetched);
      await prefs.setString(_cacheKey, jsonEncode(settings.toJson()));
      return settings;
    } catch (_) {
      final cached = prefs.getString(_cacheKey);
      if (cached == null) return NotificationSoundSettings.defaults;
      try {
        return NotificationSoundSettings.fromJson(jsonDecode(cached));
      } catch (_) {
        return NotificationSoundSettings.defaults;
      }
    }
  }

  Future<String> _ensureDownloaded(NotificationChannelApi api, String file) async {
    final path = '${await api.soundsDirectory()}/$file';
    if (!await io.fileExists(path)) {
      final bytes = await _download(Uri.parse('$notificationSoundsBucketUrl/$file'));
      if (!_looksLikeWav(bytes)) throw const FormatException('Not a WAV file');
      await io.writeFileBytes(path, bytes);
    }
    return api.contentUriFor(path);
  }

  Future<void> _removeUnusedFiles(NotificationChannelApi api, Set<String> keep) async {
    try {
      final dir = await api.soundsDirectory();
      for (final name in await io.listFileNames(dir)) {
        if (!keep.contains(name)) await io.deleteFile('$dir/$name');
      }
    } catch (_) {
      // Tidying up can wait for the next run.
    }
  }

  static bool _looksLikeWav(Uint8List bytes) =>
      bytes.length > 44 &&
      bytes.length <= _maxSoundBytes &&
      ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
      ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WAVE';

  static Future<Uint8List> _httpDownload(Uri url) async {
    final response = await http.get(url).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', url);
    return response.bodyBytes;
  }
}
