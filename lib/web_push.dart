import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'l10n/app_localizations.dart';
import 'push_notifications.dart';
import 'web_env.dart';

/// The project's own web push key (Firebase console > Project settings >
/// Cloud Messaging > Web Push certificates). Null uses Firebase's shared
/// default key, which works the same; set it to use the project's own.
/// Changing it later gives every browser a new token, which the app
/// registers again on its next start.
const String? webPushVapidKey = null;

/// Where this browser stands with push notifications.
enum WebPushStatus {
  /// Still finding out.
  checking,

  /// This browser can't receive pushes (an old iPhone, an in-app browser).
  unsupported,

  /// An iPhone or iPad in a Safari tab: iOS only allows pushes to an app
  /// added to the Home Screen.
  needsInstall,

  /// Can be turned on; the person hasn't been asked yet.
  available,

  /// On: this browser is registered for the signed-in account's pushes.
  enabled,

  /// The person (or the browser) blocked notifications for the site.
  denied,
}

/// Push notifications for the web build, including the app added to an
/// iPhone's Home Screen (iOS 16.4+).
///
/// The Android app joins its FCM topics itself (public-events, group-<id>,
/// user-<uid>). A browser can't, so this registers the browser's token with
/// the web-push-register Supabase function, which joins the same topics
/// for it on the server: the account comes from the sign-in, the groups
/// from the database, never from the browser. The push functions then
/// reach web and Android alike with no change.
///
/// Unlike Android, the browser only asks for permission after a tap (iOS
/// refuses otherwise), so nothing is asked at start: [WebPushBanner] and
/// the Settings tile call [enable].
class WebPushNotificationService implements PushNotificationService {
  WebPushNotificationService({
    FirebaseMessaging? messaging,
    Future<void> Function(Map<String, dynamic> body)? callServer,
  })  : _providedMessaging = messaging,
        _callServer = callServer ?? _invokeRegisterFunction {
    current = this;
  }

  /// The one the app runs with, for Settings (null outside the web build).
  static WebPushNotificationService? current;

  final FirebaseMessaging? _providedMessaging;
  FirebaseMessaging get _messaging => _providedMessaging ?? FirebaseMessaging.instance;
  final Future<void> Function(Map<String, dynamic> body) _callServer;

  final ValueNotifier<WebPushStatus> status = ValueNotifier(WebPushStatus.checking);

  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  bool _initialized = false;
  String? _userId;
  String? _token;
  Future<void>? _syncing;
  bool _syncAgain = false;

  void Function(String eventId)? _onEventReminder;
  void Function(String eventId)? _onNotificationTapped;
  void Function(ChatPushMessage message)? _onChatMessage;
  void Function(String eventId)? _onChatNotificationTapped;
  bool Function(String eventId)? _isChatOpen;

  static Future<void> _invokeRegisterFunction(Map<String, dynamic> body) async {
    await Supabase.instance.client.functions.invoke('web-push-register', body: body);
  }

  @override
  Future<void> initialize({
    void Function()? onAppUpdateAvailable,
    void Function(String eventId)? onEventReminder,
    void Function(String eventId)? onNotificationTapped,
    void Function(ChatPushMessage message)? onChatMessage,
    void Function(String eventId)? onChatNotificationTapped,
    bool Function(String eventId)? isChatOpen,
  }) async {
    // App updates aren't pushed to the web: the site is always the latest.
    _onEventReminder = onEventReminder;
    _onNotificationTapped = onNotificationTapped;
    _onChatMessage = onChatMessage;
    _onChatNotificationTapped = onChatNotificationTapped;
    _isChatOpen = isChatOpen;

    await _foregroundSubscription?.cancel();
    _foregroundSubscription = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

    if (!_initialized) {
      _initialized = true;
      listenForNotificationTaps(_handleTap);
      final launchTap = takeLaunchNotificationTap();
      if (launchTap != null) _handleTap(launchTap.$1, launchTap.$2);
    }
    await refreshStatus();
  }

  /// Works out [status] again (the person may have changed the browser's
  /// permission meanwhile), and keeps an allowed browser registered.
  Future<void> refreshStatus() async {
    try {
      final supported = await _messaging.isSupported();
      if (!supported) {
        status.value = isIosBrowser() && !isRunningStandalone()
            ? WebPushStatus.needsInstall
            : WebPushStatus.unsupported;
        return;
      }
      final settings = await _messaging.getNotificationSettings();
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          status.value = WebPushStatus.enabled;
          unawaited(_sync());
        case AuthorizationStatus.denied:
          status.value = WebPushStatus.denied;
        case AuthorizationStatus.notDetermined:
          status.value = WebPushStatus.available;
      }
    } catch (_) {
      status.value = WebPushStatus.unsupported;
    }
  }

  /// Asks for permission and registers this browser. Call it straight from
  /// a tap, before anything else is awaited: iOS only shows the question
  /// in direct answer to one. Returns whether pushes are now on.
  Future<bool> enable() async {
    final NotificationSettings settings;
    try {
      settings = await _messaging.requestPermission();
    } catch (_) {
      return false;
    }
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      status.value = WebPushStatus.denied;
      return false;
    }
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    try {
      await _register();
    } catch (_) {
      return false;
    }
    status.value = WebPushStatus.enabled;
    return true;
  }

  @override
  Future<void> syncTopics(List<String> groupIds) async {
    // The server reads the groups itself; this only says "something
    // changed, register again".
    await _sync();
  }

  @override
  Future<void> syncUserTopic(String? userId) async {
    final previous = _userId;
    _userId = userId;
    if (userId == null) {
      if (previous != null) await _unregister();
      return;
    }
    await _sync();
  }

  /// Registers again, at most one call at a time: sign-in calls both
  /// syncTopics and syncUserTopic, and a burst collapses into one more run.
  Future<void> _sync() {
    if (_syncing != null) {
      _syncAgain = true;
      return _syncing!;
    }
    final run = () async {
      do {
        _syncAgain = false;
        if (_userId == null || status.value != WebPushStatus.enabled) return;
        try {
          await _register();
        } catch (_) {
          // Offline or similar: tried again at the next start or change.
        }
      } while (_syncAgain);
    }();
    _syncing = run.whenComplete(() => _syncing = null);
    return _syncing!;
  }

  Future<void> _register() async {
    if (_userId == null) return;
    final token = await _messaging.getToken(vapidKey: webPushVapidKey);
    if (token == null) throw StateError('No push token');
    _token = token;
    await _callServer({'action': 'register', 'token': token});
  }

  /// Signed out: this browser stops getting that account's pushes.
  Future<void> _unregister() async {
    try {
      final token = _token ??
          (status.value == WebPushStatus.enabled ? await _messaging.getToken(vapidKey: webPushVapidKey) : null);
      if (token == null) return;
      await _callServer({'action': 'unregister', 'token': token});
    } catch (_) {
      // Best effort; the next sign-in on this browser re-registers it to
      // whoever signs in.
    }
  }

  /// A push that arrives while the app is on screen: the browser shows
  /// nothing then, so the app's own toasts take over.
  void _handleForegroundMessage(RemoteMessage message) {
    final eventId = message.data['eventId'] as String?;
    if (eventId == null) return;
    switch (message.data['type']) {
      case 'event_reminder':
        _onEventReminder?.call(eventId);
      case 'chat_message':
        if (_isChatOpen?.call(eventId) ?? false) return;
        _onChatMessage?.call(ChatPushMessage(
          eventId: eventId,
          authorName: message.data['authorName'] as String?,
          preview: message.data['preview'] as String?,
        ));
    }
  }

  void _handleTap(String pushType, String eventId) {
    if (pushType == 'chat_message' && _onChatNotificationTapped != null) {
      _onChatNotificationTapped!(eventId);
    } else {
      _onNotificationTapped?.call(eventId);
    }
  }
}

/// The card that offers push notifications: turn them on, or (on an iPhone
/// in a Safari tab) how to add the app to the Home Screen first. [compact]
/// is the home-screen banner, which can be put off; otherwise it's the
/// Settings tile, which also shows when pushes are on or blocked.
class WebPushCard extends StatefulWidget {
  const WebPushCard({super.key, required this.service, this.compact = false});

  final WebPushNotificationService service;
  final bool compact;

  @override
  State<WebPushCard> createState() => _WebPushCardState();
}

class _WebPushCardState extends State<WebPushCard> {
  static const _dismissedPrefKey = 'web_push_banner_dismissed';

  bool _dismissed = false;
  bool _working = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.compact) {
      // Shown again after a while: the banner is the only place most
      // people will see this.
      unawaited(SharedPreferences.getInstance().then((prefs) {
        final at = prefs.getInt(_dismissedPrefKey);
        final recent = at != null &&
            DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)) < const Duration(days: 14);
        if (recent && mounted) setState(() => _dismissed = true);
      }));
    }
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_dismissedPrefKey, DateTime.now().millisecondsSinceEpoch);
  }

  void _turnOn() {
    // enable() must be the first thing awaited after the tap (see there).
    final pending = widget.service.enable();
    setState(() {
      _working = true;
      _failed = false;
    });
    unawaited(pending.then((on) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _failed = !on && widget.service.status.value != WebPushStatus.denied;
      });
    }));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WebPushStatus>(
      valueListenable: widget.service.status,
      builder: (context, status, _) {
        final l10n = AppLocalizations.of(context)!;
        final offer = status == WebPushStatus.available || status == WebPushStatus.needsInstall;
        if (status == WebPushStatus.checking || status == WebPushStatus.unsupported) {
          return const SizedBox.shrink();
        }
        if (widget.compact && (!offer || _dismissed)) return const SizedBox.shrink();

        final (icon, title, body) = switch (status) {
          WebPushStatus.needsInstall => (
              FontAwesomeIcons.squarePlus,
              l10n.webPushInstallTitle,
              l10n.webPushInstallBody,
            ),
          WebPushStatus.enabled => (FontAwesomeIcons.bell, l10n.webPushOnSummary, l10n.webPushOnBody),
          WebPushStatus.denied => (FontAwesomeIcons.bellSlash, l10n.webPushTitle, l10n.webPushBlockedBody),
          _ => (FontAwesomeIcons.bell, l10n.webPushTitle, l10n.webPushOffBody),
        };
        final colorScheme = Theme.of(context).colorScheme;
        final onColor = widget.compact ? colorScheme.onSecondaryContainer : colorScheme.onSurface;
        final mutedColor = widget.compact ? colorScheme.onSecondaryContainer : colorScheme.onSurfaceVariant;

        final content = Padding(
          padding: widget.compact
              ? const EdgeInsets.fromLTRB(16, 10, 8, 10)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: FaIcon(icon, size: 18, color: onColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(color: onColor, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(body, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: mutedColor)),
                    if (_failed)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          l10n.webPushFailed,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.error),
                        ),
                      ),
                    if (status == WebPushStatus.available || widget.compact)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (status == WebPushStatus.available)
                              FilledButton(
                                key: const Key('web-push-turn-on'),
                                onPressed: _working ? null : _turnOn,
                                child: _working
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Text(l10n.webPushTurnOn),
                              ),
                            if (widget.compact)
                              TextButton(
                                key: const Key('web-push-dismiss'),
                                onPressed: () => unawaited(_dismiss()),
                                child: Text(l10n.webPushDismiss, style: TextStyle(color: onColor)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );

        if (widget.compact) {
          return Material(
            key: const Key('web-push-banner'),
            color: colorScheme.secondaryContainer,
            child: content,
          );
        }
        return Material(
          key: const Key('web-push-settings'),
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(20),
          child: content,
        );
      },
    );
  }
}
