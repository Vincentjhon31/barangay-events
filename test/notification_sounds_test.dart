import 'dart:io';
import 'dart:typed_data';

import 'package:eCalendar/notification_sounds.dart';
import 'package:eCalendar/push_notifications.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeChannels implements NotificationChannelApi {
  _FakeChannels(this.directory, [Iterable<String> existing = const []]) : ids = {...existing};

  final String directory;
  final Set<String> ids;
  final Map<String, AndroidNotificationChannel> created = {};
  final List<String> deleted = [];

  @override
  Future<void> create(AndroidNotificationChannel channel) async {
    created[channel.id] = channel;
    ids.add(channel.id);
  }

  @override
  Future<void> delete(String channelId) async {
    deleted.add(channelId);
    ids.remove(channelId);
  }

  @override
  Future<List<String>> listIds() async => ids.toList();

  @override
  Future<String> soundsDirectory() async => directory;

  @override
  Future<String> contentUriFor(String path) async => 'content://test${Uri.file(path).path}';
}

Uint8List _wav() {
  final bytes = Uint8List(100);
  bytes.setAll(0, 'RIFF'.codeUnits);
  bytes.setAll(8, 'WAVE'.codeUnits);
  return bytes;
}

void main() {
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('sounds_test');
  });
  tearDown(() => temp.delete(recursive: true));

  group('settings', () {
    test('defaults: current sound for new events, double chime, bubble pop', () {
      final s = NotificationSoundSettings.fromJson(null);
      expect(s.soundFor(NotificationSoundKind.newEvent), 'in_app_notify');
      expect(s.soundFor(NotificationSoundKind.event), 'snd_event_double_chime');
      expect(s.soundFor(NotificationSoundKind.chat), 'snd_chat_bubble');
    });

    test('unknown or unsafe values fall back to the default', () {
      final s = NotificationSoundSettings.fromJson({
        'new_event': 'snd_nope',
        'event': 'custom:../../x.wav',
        'chat': 7,
      });
      expect(s.toJson(), NotificationSoundSettings.defaults.toJson());
    });

    test('channel ids match the push functions (see notification_sounds.test.mjs)', () {
      expect(notificationChannelIdFor(NotificationSoundKind.newEvent, 'in_app_notify'), 'ns_new_event_in_app_notify');
      expect(notificationChannelIdFor(NotificationSoundKind.chat, 'snd_chat_wood_tap'), 'ns_chat_snd_chat_wood_tap');
      expect(notificationChannelIdFor(NotificationSoundKind.event, 'custom:event-lx2k3m-a9f3.wav'), 'ns_event_c_eventlx2k3ma9f3');
      expect(customSoundFileName('custom:event-lx2k3m-a9f3.wav'), 'event-lx2k3m-a9f3.wav');
      expect(customSoundFileName('snd_chat_bubble'), isNull);
    });

    test('each kind of push picks its sound', () {
      expect(FirebasePushNotificationService.soundKindFor({'type': 'chat_message'}), NotificationSoundKind.chat);
      expect(FirebasePushNotificationService.soundKindFor({'type': 'event_reminder'}), NotificationSoundKind.event);
      expect(FirebasePushNotificationService.soundKindFor({'changeType': 'INSERT'}), NotificationSoundKind.newEvent);
      expect(FirebasePushNotificationService.soundKindFor({'changeType': 'UPDATE'}), NotificationSoundKind.event);
      expect(FirebasePushNotificationService.soundKindFor({'changeType': 'DELETE'}), NotificationSoundKind.event);
      expect(FirebasePushNotificationService.soundKindFor({'type': 'app_update'}), isNull);
    });
  });

  group('sync', () {
    test('makes one channel per kind with its built-in sound, and removes old ones', () async {
      final api = _FakeChannels(temp.path, ['ns_chat_snd_chat_wood_tap', 'event_updates_v2']);
      final manager = NotificationSoundManager(fetchSettings: () async => null);
      await manager.sync(api);

      expect(api.created.keys, unorderedEquals(['ns_new_event_in_app_notify', 'ns_event_snd_event_double_chime', 'ns_chat_snd_chat_bubble']));
      final chat = api.created['ns_chat_snd_chat_bubble']!;
      expect(chat.sound, isA<RawResourceAndroidNotificationSound>());
      expect(chat.sound!.sound, 'snd_chat_bubble');
      expect(chat.importance, Importance.high);
      expect(api.deleted, ['ns_chat_snd_chat_wood_tap']);
      expect(api.ids, contains('event_updates_v2')); // not ours to remove
      expect(manager.channelFor(NotificationSoundKind.chat)?.id, 'ns_chat_snd_chat_bubble');
    });

    test('downloads an uploaded sound once and plays it from a content address', () async {
      final api = _FakeChannels(temp.path);
      final urls = <Uri>[];
      final manager = NotificationSoundManager(
        fetchSettings: () async => {'chat': 'custom:chat-abc123-x1y2.wav'},
        download: (url) async {
          urls.add(url);
          return _wav();
        },
      );
      await manager.sync(api);
      await manager.sync(api);

      expect(urls, [Uri.parse('$notificationSoundsBucketUrl/chat-abc123-x1y2.wav')]);
      final channel = api.created['ns_chat_c_chatabc123x1y2']!;
      expect(channel.sound, isA<UriAndroidNotificationSound>());
      expect(channel.sound!.sound, startsWith('content://'));
      expect(File('${temp.path}/chat-abc123-x1y2.wav').existsSync(), isTrue);
    });

    test('a failed download keeps the kind\'s existing channel and retries later', () async {
      final api = _FakeChannels(temp.path, ['ns_chat_snd_chat_bubble']);
      final manager = NotificationSoundManager(
        fetchSettings: () async => {'chat': 'custom:chat-abc123-x1y2.wav'},
        download: (_) async => throw const SocketException('offline'),
      );
      await manager.sync(api);

      expect(api.deleted, isEmpty);
      expect(api.created.keys, isNot(contains('ns_chat_c_chatabc123x1y2')));
      expect(api.created.keys, contains('ns_event_snd_event_double_chime'));
    });

    test('a file that is not a WAV is refused', () async {
      final api = _FakeChannels(temp.path);
      final manager = NotificationSoundManager(
        fetchSettings: () async => {'event': 'custom:event-abc123-x1y2.wav'},
        download: (_) async => Uint8List.fromList(List.filled(100, 60)),
      );
      await manager.sync(api);
      expect(api.created.keys, isNot(contains('ns_event_c_eventabc123x1y2')));
      expect(File('${temp.path}/event-abc123-x1y2.wav').existsSync(), isFalse);
    });

    test('offline start uses the last setting seen', () async {
      final online = NotificationSoundManager(fetchSettings: () async => {'chat': 'snd_chat_wood_tap'});
      await online.sync(_FakeChannels(temp.path));

      final api = _FakeChannels(temp.path);
      final offline = NotificationSoundManager(fetchSettings: () async => throw const SocketException('offline'));
      await offline.sync(api);
      expect(api.created.keys, contains('ns_chat_snd_chat_wood_tap'));
    });

    test('sounds no longer chosen are deleted from the phone', () async {
      File('${temp.path}/chat-old111-aaaa.wav').writeAsBytesSync(_wav());
      final manager = NotificationSoundManager(fetchSettings: () async => null);
      await manager.sync(_FakeChannels(temp.path));
      expect(File('${temp.path}/chat-old111-aaaa.wav').existsSync(), isFalse);
    });
  });
}
