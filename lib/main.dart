import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import 'add_event_page.dart';
import 'app_update_service.dart';
import 'app_update_service_factory.dart';
import 'update_download_dialog.dart';
import 'attachment_gallery.dart';
import 'auth_service.dart';
import 'avatar_image.dart';
import 'chats_page.dart';
import 'day_detail_page.dart';
import 'day_timeline_view.dart';
import 'event_calendars.dart';
import 'event_chat_activity.dart';
import 'event_chat_page.dart';
import 'event_colors.dart';
import 'event_conflicts.dart';
import 'event_store.dart';
import 'firebase_options.dart';
import 'l10n/app_localizations.dart';
import 'liquid_glass_components.dart';
import 'offline_cache.dart';
import 'manila_clock.dart';
import 'numeric_keypad.dart';
import 'profile_pages.dart';
import 'push_notifications.dart';
import 'reset_password_page.dart';
import 'responsive_scale.dart';
import 'notification_sounds.dart';
import 'seasonal_theme.dart';
import 'splash_screen.dart';
import 'theme_controller.dart';
import 'web_push.dart';
import 'whats_new.dart';

bool get _isWindowManagerSupported => !kIsWeb && Platform.isWindows;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_isWindowManagerSupported) {
    await windowManager.ensureInitialized();
  }
  // Only saved settings (no network), so it's quick: the splash needs them
  // to show in the person's own theme, style and season.
  final themeController = await ThemeController.load();
  // The splash (lib/splash_screen.dart) plays while the start-up work below
  // runs, instead of a blank screen. The web build has its own splash in
  // HTML (web/splash.js), which shows before Flutter has even loaded and
  // leaves at Flutter's first frame — so there the app is built first and
  // that first frame is the real app, not an empty placeholder.
  if (kIsWeb) {
    runApp(await _bootstrap(themeController));
  } else {
    runApp(SplashGate(
      themeController: themeController,
      buildTheme: _buildTheme,
      bootstrap: () => _bootstrap(themeController),
    ));
  }
}

Future<Widget> _bootstrap(ThemeController themeController) async {
  await Supabase.initialize(
    url: 'https://xuxnoydakqembrytdbyz.supabase.co',
    anonKey: 'sb_publishable_XnqlZ-m2efmbasNuZ7fyVg_74qTnghA',
  );

  var firebaseReady = false;
  try {
    // Android reads google-services.json; the web build passes its
    // settings from lib/firebase_options.dart. On the web this also loads
    // Firebase's scripts from Google's CDN, so a start without internet
    // (the app works from its saved copy) gives up rather than wait.
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)
        .timeout(const Duration(seconds: 10));
    firebaseReady = true;
  } catch (_) {
    // No Firebase config for this platform (Windows has none) — the app
    // still works, it just won't get pushes.
  }

  themeController.seasonConfigFetcher = () => Supabase.instance.client.rpc('get_seasonal_theme');
  unawaited(themeController.refreshSeasonConfig());
  final PushNotificationService pushService =
      !firebaseReady
          ? const NoopPushNotificationService()
          // Web (and the app added to an iPhone's Home Screen): pushes go
          // through web/firebase-messaging-sw.js; see lib/web_push.dart.
          : kIsWeb
          ? WebPushNotificationService()
          : FirebasePushNotificationService(
              // The superadmin's notification sounds (portal: System ->
              // Notification sounds); see lib/notification_sounds.dart.
              soundManager: NotificationSoundManager(
                fetchSettings: () => Supabase.instance.client.rpc('get_notification_sounds'),
              ),
            );

  // DateFormat throws if a locale's symbol/day-name data hasn't been loaded
  // yet — load both supported locales upfront rather than only whichever
  // one happens to be active at first launch.
  await initializeDateFormatting('en');
  await initializeDateFormatting('fil');

  return BarangayCalendarApp(
    themeController: themeController,
    // Resolves to the download-page checker on io platforms and to null on
    // web, where there's no app binary to update (and no dart:io to check
    // with). Every updateService call site is already null-safe.
    updateService: createDefaultUpdateService(),
    // One instance for the whole process (every sign-in reuses it) — see
    // FirebasePushNotificationService for why a fresh one per sign-in
    // stacked duplicate notifications.
    pushNotificationServiceFactory: () async => pushService,
  );
}

ThemeData _buildTheme(Brightness brightness, Season? season) {
  final isDark = brightness == Brightness.dark;
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      // A season changes the highlight color everywhere at once.
      seedColor: season?.seed ?? const Color(0xFF2B7FFF),
      brightness: brightness,
    ),
    scaffoldBackgroundColor:
        isDark ? const Color(0xFF05070C) : const Color(0xFFF8FCFF),
    useMaterial3: true,
  );
}

class BarangayCalendarApp extends StatefulWidget {
  BarangayCalendarApp({
    super.key,
    this.updateService,
    this.authServiceFactory,
    this.eventRepositoryFactory,
    this.pushNotificationServiceFactory,
    ThemeController? themeController,
  }) : themeController = themeController ?? ThemeController();

  final AppUpdateService? updateService;
  final Future<AppAuthService> Function()? authServiceFactory;
  final Future<EventRepository> Function()? eventRepositoryFactory;

  /// Defaults to [NoopPushNotificationService] — unlike the other
  /// factories above, constructing the *real* Firebase service has side
  /// effects the instant it's used, and `Firebase.initializeApp()` is only
  /// ever called from `main()` (never by widget tests), so a real default
  /// here would crash every existing test. `main()` explicitly opts in.
  final Future<PushNotificationService> Function()?
      pushNotificationServiceFactory;
  final ThemeController themeController;

  @override
  State<BarangayCalendarApp> createState() => _BarangayCalendarAppState();
}

/// What an unauthenticated visitor has chosen, above the real sign-in gate.
/// Deliberately held in memory only (never persisted) — a fresh app launch
/// always starts back at [pending], so the Guest-or-Register/Login choice
/// reappears every time until there's a real signed-in session.
enum _PreAuthChoice { pending, guest, loginFlow }

class _BarangayCalendarAppState extends State<BarangayCalendarApp> {
  late final Future<AppAuthService> _authServiceFuture;
  AppAuthService? _resolvedAuthService;
  _PreAuthChoice _preAuthChoice = _PreAuthChoice.pending;
  StreamSubscription<void>? _recoverySubscription;

  /// True from the moment a "Forgot password?" reset link's
  /// AuthChangeEvent.passwordRecovery fires (see
  /// AppAuthService.passwordRecoveryEvents) until ResetPasswordPage's own
  /// save succeeds — overrides the normal signed-in/signed-out routing
  /// below regardless of [authStateChanges], since a recovery session
  /// still reads as "signed in" there.
  bool _inPasswordRecovery = false;

  @override
  void initState() {
    super.initState();
    _authServiceFuture = widget.authServiceFactory?.call() ??
        Future.value(SupabaseAuthService(Supabase.instance.client));
    unawaited(_authServiceFuture.then((authService) {
      if (!mounted) return;
      _resolvedAuthService = authService;
      _recoverySubscription = authService.passwordRecoveryEvents.listen((_) {
        if (mounted) setState(() => _inPasswordRecovery = true);
      });
    }));
  }

  @override
  void dispose() {
    unawaited(_recoverySubscription?.cancel());
    unawaited(_resolvedAuthService?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.themeController,
      builder: (context, _) {
        // Every plain DateFormat(pattern) call throughout the app (no
        // explicit locale arg) picks this up automatically — so switching
        // the language also localizes month/day names in the in-scope
        // Calendar/Feed screens without threading a locale through every
        // call site individually.
        Intl.defaultLocale = widget.themeController.locale.toString();
        return MaterialApp(
          title: 'eBongabong Calendar',
          theme: _buildTheme(Brightness.light, widget.themeController.activeSeason),
          darkTheme: _buildTheme(Brightness.dark, widget.themeController.activeSeason),
          themeMode: widget.themeController.themeMode,
          locale: widget.themeController.locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => ResponsiveScaler(
            displayMode: widget.themeController.displayMode,
            child: AppStyleScope(
              style: widget.themeController.uiStyle,
              child: SeasonScope(
                season: widget.themeController.activeSeason,
                effects: widget.themeController.seasonEffects,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
          home: FutureBuilder<AppAuthService>(
            future: _authServiceFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }

              final authService = snapshot.data;
              if (authService == null) {
                return const Scaffold(
                  body: Center(child: Text('Could not load authentication.')),
                );
              }

              if (_inPasswordRecovery) {
                return ResetPasswordPage(
                  authService: authService,
                  onDone: () => setState(() => _inPasswordRecovery = false),
                );
              }

              return StreamBuilder<bool>(
                stream: authService.authStateChanges(),
                initialData: authService.isSignedIn,
                builder: (context, authSnapshot) {
                  final signedIn = authSnapshot.data ?? false;

                  if (!signedIn) {
                    switch (_preAuthChoice) {
                      case _PreAuthChoice.pending:
                        return WelcomeScreen(
                          onContinueAsGuest: () => setState(
                              () => _preAuthChoice = _PreAuthChoice.guest),
                          onRegisterLogin: () => setState(
                              () => _preAuthChoice = _PreAuthChoice.loginFlow),
                        );
                      case _PreAuthChoice.guest:
                        return GuestShell(
                          themeController: widget.themeController,
                          eventRepositoryFactory:
                              widget.eventRepositoryFactory ??
                                  createEventRepository,
                          // Back to the Welcome choice (Guest vs.
                          // Register/Login), not straight into the sign-in
                          // form — matches the button's "back" framing.
                          onExitGuestMode: () => setState(() =>
                              _preAuthChoice = _PreAuthChoice.pending),
                        );
                      case _PreAuthChoice.loginFlow:
                        return SignInScreen(
                          authService: authService,
                          onBack: () => setState(
                              () => _preAuthChoice = _PreAuthChoice.pending),
                        );
                    }
                  }

                  return AuthenticatedShell(
                    updateService: widget.updateService,
                    authService: authService,
                    themeController: widget.themeController,
                    eventRepositoryFactory:
                        widget.eventRepositoryFactory ?? createEventRepository,
                    pushNotificationServiceFactory:
                        widget.pushNotificationServiceFactory ??
                            () async => const NoopPushNotificationService(),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

class AuthenticatedShell extends StatefulWidget {
  const AuthenticatedShell({
    super.key,
    required this.updateService,
    required this.authService,
    required this.themeController,
    required this.eventRepositoryFactory,
    required this.pushNotificationServiceFactory,
  });

  final AppUpdateService? updateService;
  final AppAuthService authService;
  final ThemeController themeController;
  final Future<EventRepository> Function() eventRepositoryFactory;
  final Future<PushNotificationService> Function()
      pushNotificationServiceFactory;

  @override
  State<AuthenticatedShell> createState() => _AuthenticatedShellState();
}

class _AuthenticatedShellState extends State<AuthenticatedShell> {
  late final Future<EventRepository> _eventRepositoryFuture;
  late final Future<PushNotificationService> _pushServiceFuture;
  EventRepository? _resolvedRepository;

  @override
  void initState() {
    super.initState();
    _eventRepositoryFuture = widget.eventRepositoryFactory();
    _pushServiceFuture = widget.pushNotificationServiceFactory();
    unawaited(_eventRepositoryFuture.then((repository) {
      if (mounted) {
        _resolvedRepository = repository;
      }
    }));

    widget.themeController.attachAuthService(widget.authService);
    unawaited(widget.authService.reportAppVersion());
    unawaited(widget.authService.fetchPreferences().then((prefs) {
      if (prefs == null || !mounted) return;
      unawaited(widget.themeController.applyRemote(
        themeMode: prefs.themeMode,
        uiStyle: prefs.uiStyle,
        language: prefs.language,
        displayMode: prefs.displayMode,
        reminderPreference: prefs.reminderPreference,
        calendarCellStyle: prefs.calendarCellStyle,
      ));
    }));
  }

  @override
  void dispose() {
    widget.themeController.detachAuthService();
    unawaited(_resolvedRepository?.dispose());
    // Signing out is what disposes this shell: stop this device receiving
    // that account's reminders and its groups' pushes. (A shell rebuilt
    // while still signed in skips this — the new one re-syncs right away.)
    if (!widget.authService.isSignedIn) {
      unawaited(_pushServiceFuture.then((service) async {
        await service.syncUserTopic(null);
        await service.syncTopics(const []);
      }).catchError((_) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EventRepository>(
      future: _eventRepositoryFuture,
      builder: (context, repositorySnapshot) {
        if (repositorySnapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final repository = repositorySnapshot.data;
        if (repository == null) {
          return const Scaffold(
            body: Center(child: Text('Could not load event storage.')),
          );
        }

        return FutureBuilder<PushNotificationService>(
          future: _pushServiceFuture,
          builder: (context, pushSnapshot) {
            final pushService = pushSnapshot.data;
            if (pushSnapshot.connectionState != ConnectionState.done ||
                pushService == null) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            return CalendarScreen(
              updateService: widget.updateService,
              authService: widget.authService,
              themeController: widget.themeController,
              eventRepository: repository,
              pushNotificationService: pushService,
            );
          },
        );
      },
    );
  }
}

/// A thin sibling of [AuthenticatedShell] for a Guest session — no real
/// account, so it skips everything [AuthenticatedShell] does to sync with
/// one (`themeController.attachAuthService`, `fetchPreferences`, push-topic
/// sync). [CalendarScreen] is constructed with `authService: null`, which
/// server-side RLS already restricts to public data regardless of any
/// client-side UI (see supabase/barangay_events.sql's "Read visible
/// events" policy — it has no `to authenticated` clause, so an anonymous
/// `anon`-role caller only ever gets `event_type = 'public'` rows).
class GuestShell extends StatefulWidget {
  const GuestShell({
    super.key,
    required this.themeController,
    required this.eventRepositoryFactory,
    required this.onExitGuestMode,
  });

  final ThemeController themeController;
  final Future<EventRepository> Function() eventRepositoryFactory;
  final VoidCallback onExitGuestMode;

  @override
  State<GuestShell> createState() => _GuestShellState();
}

class _GuestShellState extends State<GuestShell> {
  late final Future<EventRepository> _eventRepositoryFuture;
  EventRepository? _resolvedRepository;

  @override
  void initState() {
    super.initState();
    _eventRepositoryFuture = widget.eventRepositoryFactory();
    unawaited(_eventRepositoryFuture.then((repository) {
      if (mounted) {
        _resolvedRepository = repository;
      }
    }));
  }

  @override
  void dispose() {
    unawaited(_resolvedRepository?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EventRepository>(
      future: _eventRepositoryFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final repository = snapshot.data;
        if (repository == null) {
          return const Scaffold(
            body: Center(child: Text('Could not load event storage.')),
          );
        }

        return CalendarScreen(
          authService: null,
          themeController: widget.themeController,
          eventRepository: repository,
          pushNotificationService: const NoopPushNotificationService(),
          onExitGuestMode: widget.onExitGuestMode,
        );
      },
    );
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.authService, this.onBack});

  final AppAuthService authService;

  /// Returns to [WelcomeScreen] (the Guest/Register-Login choice) — present
  /// only when reached from there (see `_PreAuthChoice.loginFlow`); `null`
  /// for any other caller, which hides the back button entirely.
  final VoidCallback? onBack;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _displayNameController = TextEditingController();
  bool _isSignUpMode = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;
    final displayName = _displayNameController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.authEmailPasswordRequired)),
      );
      return;
    }

    if (_isSignUpMode && displayName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.authNameRequired)),
      );
      return;
    }

    if (_isSignUpMode && password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.authPasswordTooShort)),
      );
      return;
    }

    if (_isSignUpMode && password != confirmPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.authPasswordsDontMatch)),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      if (_isSignUpMode) {
        await widget.authService.signUp(
          email: email,
          password: password,
          displayName: displayName.isEmpty ? null : displayName,
        );

        if (!mounted) {
          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.authAccountCreated)),
        );
      } else {
        await widget.authService.signIn(email: email, password: password);
      }
    } on AuthException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.authFailedGeneric)),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  /// A small self-contained dialog (its own busy/sent state, independent
  /// of [_isSubmitting]) rather than a dedicated page — "type an email,
  /// send a link" doesn't need its own navigation stack entry. Re-tappable
  /// as-is for a resend: the dialog doesn't auto-close after sending, so
  /// tapping "Send reset link" again just re-sends.
  Future<void> _openForgotPasswordDialog() async {
    final emailController = TextEditingController(text: _emailController.text.trim());
    var sending = false;
    var sent = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final l10n = AppLocalizations.of(dialogContext)!;
          return AlertDialog(
            title: Text(l10n.forgotPasswordTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.forgotPasswordSubtitle),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('forgot-password-email-field'),
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: l10n.emailLabel),
                ),
                if (sent) ...[
                  const SizedBox(height: 10),
                  Text(
                    l10n.forgotPasswordSent,
                    style: TextStyle(color: Theme.of(dialogContext).colorScheme.primary),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const Key('forgot-password-send-button'),
                onPressed: sending
                    ? null
                    : () async {
                        final email = emailController.text.trim();
                        if (email.isEmpty) return;
                        setDialogState(() => sending = true);
                        try {
                          await widget.authService.sendPasswordResetEmail(email);
                          setDialogState(() {
                            sending = false;
                            sent = true;
                          });
                        } catch (_) {
                          setDialogState(() => sending = false);
                        }
                      },
                child: Text(sending ? l10n.pleaseWait : l10n.forgotPasswordSendButton),
              ),
            ],
          );
        },
      ),
    );
    emailController.dispose();
  }

  Widget _buildGlassField({
    required TextEditingController controller,
    required String label,
    required FaIconData icon,
    String? hint,
    TextInputType? keyboardType,
    bool obscureText = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final borderColor = colorScheme.onSurface.withValues(alpha: 0.14);

    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: glassFieldIcon(icon),
        prefixIconConstraints: glassFieldIconConstraints,
        filled: true,
        fillColor: colorScheme.onSurface.withValues(alpha: 0.05),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.6),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          const Positioned.fill(child: LiquidGlassBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            'assets/icons/Launcher_app.png',
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'eBongabong Calendar',
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.appTagline,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 28),
                      GlassPanel(
                        borderRadius: 30,
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _isSignUpMode ? l10n.signUpTitle : l10n.loginTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              l10n.authSubtitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 22),
                            if (_isSignUpMode) ...[
                              _buildGlassField(
                                controller: _displayNameController,
                                label: l10n.nameLabel,
                                icon: FontAwesomeIcons.user,
                              ),
                              const SizedBox(height: 14),
                            ],
                            _buildGlassField(
                              controller: _emailController,
                              label: l10n.emailLabel,
                              icon: FontAwesomeIcons.envelope,
                              keyboardType: TextInputType.emailAddress,
                            ),
                            const SizedBox(height: 14),
                            _buildGlassField(
                              controller: _passwordController,
                              label: l10n.passwordLabel,
                              icon: FontAwesomeIcons.lock,
                              obscureText: true,
                            ),
                            if (!_isSignUpMode)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(
                                    key: const Key('signin-forgot-password'),
                                    onPressed: _isSubmitting
                                        ? null
                                        : () => unawaited(_openForgotPasswordDialog()),
                                    child: Text(l10n.forgotPasswordLink),
                                  ),
                                ],
                              ),
                            if (_isSignUpMode) ...[
                              const SizedBox(height: 14),
                              _buildGlassField(
                                controller: _confirmPasswordController,
                                label: l10n.confirmPasswordLabel,
                                icon: FontAwesomeIcons.lock,
                                obscureText: true,
                              ),
                            ],
                            const SizedBox(height: 22),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18)),
                              ),
                              onPressed: _isSubmitting ? null : _submit,
                              child: Text(
                                _isSubmitting
                                    ? l10n.pleaseWait
                                    : (_isSignUpMode
                                        ? l10n.createAccountButton
                                        : l10n.loginButton),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            TextButton(
                              onPressed: _isSubmitting
                                  ? null
                                  : () {
                                      setState(() {
                                        _isSignUpMode = !_isSignUpMode;
                                      });
                                    },
                              child: Text(
                                _isSignUpMode
                                    ? l10n.haveAccountPrompt
                                    : l10n.needAccountPrompt,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Painted after (on top of) the scrollable form above, so it
          // stays reliably tappable regardless of that content's height —
          // a Positioned overlay button ordered *before* a same-Stack
          // Scrollable can end up shadowed by the Scrollable's own
          // full-bounds hit-testable area once its content grows taller
          // than the viewport.
          if (widget.onBack != null)
            Positioned(
              top: 8,
              left: 8,
              child: SafeArea(
                child: InkWell(
                  key: const Key('signin-back-to-welcome'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: widget.onBack,
                  child: IconBadge(
                    icon: FontAwesomeIcons.chevronLeft,
                    tint: colorScheme.primary,
                    size: 44,
                    iconSize: 16,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The first thing an unauthenticated visitor sees, on every platform, on
/// every launch (this choice is never remembered — see [_PreAuthChoice]):
/// a prominent "Continue as Guest" button for read-only access with no
/// account, and a secondary "Register / Login" link below it for the full
/// experience. A dedicated screen rather than a third button folded into
/// [SignInScreen]'s existing sign-in/sign-up form, since that screen
/// already toggles between two concerns of its own.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.onContinueAsGuest,
    required this.onRegisterLogin,
  });

  final VoidCallback onContinueAsGuest;
  final VoidCallback onRegisterLogin;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          const Positioned.fill(child: LiquidGlassBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            'assets/icons/Launcher_app.png',
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'eBongabong Calendar',
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.appTagline,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 28),
                      GlassPanel(
                        borderRadius: 30,
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton(
                              key: const Key('welcome-continue-as-guest'),
                              style: FilledButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18)),
                              ),
                              onPressed: onContinueAsGuest,
                              child: Text(
                                l10n.continueAsGuestButton,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextButton(
                              key: const Key('welcome-register-login'),
                              onPressed: onRegisterLogin,
                              child: Text(l10n.registerOrLoginButton),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// How the Calendar tab presents events: a month grid, a week strip, or a
/// month-by-month agenda list.
enum _CalendarViewMode { month, week, list, day }

/// Within List view: browse one month at a time (the original behavior),
/// or a flat "Upcoming" feed sorted by distance from today regardless of
/// month, with an ascending/descending toggle.
enum _ListSubMode { byMonth, upcoming }

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    this.updateService,
    this.authService,
    required this.themeController,
    required this.eventRepository,
    required this.pushNotificationService,
    this.onExitGuestMode,
  });

  final AppUpdateService? updateService;
  final AppAuthService? authService;
  final ThemeController themeController;
  final EventRepository eventRepository;
  final PushNotificationService pushNotificationService;

  /// Present only for a Guest session (see [GuestShell]) — lets the guest
  /// scaffold's own back button hand control back to
  /// `_BarangayCalendarAppState` to show [WelcomeScreen] again (the
  /// Guest/Register-Login choice, not straight into the sign-in form).
  /// `null` for every normal, signed-in [CalendarScreen] (via
  /// [AuthenticatedShell]).
  final VoidCallback? onExitGuestMode;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

/// What kind of toast is being shown — drives the label/icon/tap behavior
/// in _buildNewEventBanner. [newEvent]/[newEvents] come from the realtime
/// event stream (_detectNewlyPostedEvents); [reminder] comes from a
/// foreground `user-<uid>` FCM push (see send-event-reminders and
/// PushNotificationService.onEventReminder); [chat] from a foreground chat
/// push (send-chat-notification / PushNotificationService.onChatMessage).
enum _NoticeKind { newEvent, newEvents, reminder, chat }

/// A single toast is either about one specific event (tapping opens it) —
/// whether that's a freshly-posted event or a reminder for an
/// already-known one — or, when several new events arrived in the same
/// realtime batch, a coalesced count (tapping just jumps to the Feed tab).
class _NewEventNotice {
  const _NewEventNotice.single(this.event)
      : count = 1,
        kind = _NoticeKind.newEvent,
        chat = null;
  const _NewEventNotice.multiple(this.count)
      : event = null,
        kind = _NoticeKind.newEvents,
        chat = null;
  const _NewEventNotice.reminder(this.event)
      : count = 1,
        kind = _NoticeKind.reminder,
        chat = null;
  const _NewEventNotice.chat(this.event, ChatPushMessage this.chat)
      : count = 1,
        kind = _NoticeKind.chat;

  final BarangayEvent? event;
  final int count;
  final _NoticeKind kind;

  /// Who wrote what, for a [_NoticeKind.chat] toast.
  final ChatPushMessage? chat;
}

class _CalendarScreenState extends State<CalendarScreen> with WidgetsBindingObserver {
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  _CalendarViewMode _viewMode = _CalendarViewMode.month;
  DateTime _listMonth = DateTime(DateTime.now().year, DateTime.now().month);
  _ListSubMode _listSubMode = _ListSubMode.byMonth;
  bool _upcomingAscending = true; // true = soonest first
  AppUpdateInfo? _availableUpdate;
  bool _checkingForUpdate = false;
  int _selectedTab = 0;
  AppUserProfile? _userProfile;
  final Set<String> _typeFilters = {}; // empty = show all event types
  final _calendarSearchController = TextEditingController();
  String _calendarSearchQuery = '';

  // Which of the signed-in user's own groups' events should count as
  // "Group" events on the Calendar tab — empty means no restriction (every
  // joined group's events show), same "empty = show all" convention as
  // [_typeFilters]. Only ever narrowed by the user explicitly unchecking a
  // group in the picker opened from the Group filter chip (Calendar tab
  // only — Feed keeps its own simpler all-or-nothing Group filter).
  final Set<String> _selectedGroupIds = {};

  /// The user's own filter-tab order (see AppUserProfile.filterTabOrder),
  /// shared by the Calendar and Feed rows. Empty = default order.
  List<String> _filterTabOrder = const [];

  // Refreshed alongside push-topic sync (both need listMyGroups()) — used
  // by _canEditEvent to let a promoted group admin edit that group's
  // events, not just the event's own creator.
  final Set<String> _adminGroupIds = {};

  // Also refreshed alongside push-topic sync — drives the Group filter
  // chip's per-group checkbox picker (only shown once the user has more
  // than one group to choose between).
  List<BarangayGroup> _myGroups = const [];

  static const String _feedLastSeenKey = 'feed_last_seen';
  int _feedLastSeenMillis = 0; // persisted; drives the tab dot
  int _feedNewThreshold = 0; // snapshot at feed-open; drives the NEW pills

  // Independent from the Calendar tab's own _typeFilters — filtering the
  // feed shouldn't silently change what the calendar grid/list show.
  final Set<String> _feedTypeFilters = {};
  final _feedSearchController = TextEditingController();
  String _feedSearchQuery = '';

  // A long feed is otherwise an endless scroll — paginated in fixed-size
  // chunks rather than infinite-scroll/load-more, so there's a clear
  // "how much is left" sense (Prev/Next, like the List view's month nav).
  static const int _feedPageSize = 15;
  int _feedPage = 0;

  // How the Feed is ordered; remembered on this device.
  static const String _feedSortKey = 'feed_sort';
  _FeedSort _feedSort = _FeedSort.newest;

  List<BarangayEvent> _events = const [];
  bool _eventsLoaded = false;
  late StreamSubscription<List<BarangayEvent>> _eventSubscription;

  /// Chat counts/unread state behind every chat indicator, chat button and
  /// chat page — null in a guest session, which has no chat at all.
  EventChatActivity? _chatActivity;

  /// Watches this account's own `group_members` rows so a newly-approved
  /// join request (accepted from someone ELSE's session — see
  /// GroupsTab._respondToRequest) still reopens this client's event stream,
  /// instead of only refreshing after a manual visit to the Groups tab.
  /// Null for guest/kiosk-without-account sessions (see _listenToGroupMemberships).
  StreamSubscription<void>? _groupMembershipSubscription;

  /// Superadmin-made calendars (e.g. "Sports"), each shown as an extra
  /// filter tab after All/Public/Group/Personal. Kept live, so a calendar
  /// the superadmin adds or archives in the portal appears/disappears
  /// without a restart.
  List<EventCalendar> _calendars = const [];
  StreamSubscription<List<EventCalendar>>? _calendarSubscription;

  /// Which of [_calendars] this user handles (may post to / edit events
  /// in) — every one, for the superadmin.
  Set<String> _myCalendarIds = const {};

  // "Someone just posted this" banner — separate from the Feed tab's own
  // NEW-pill/unseen-dot system (which is about what's still unread), this
  // is about what just happened live while the app is open. Queued rather
  // than stacked so a burst of events shows one banner at a time.
  final List<_NewEventNotice> _newEventQueue = [];
  _NewEventNotice? _activeNewEventNotice;
  Timer? _newEventNoticeTimer;

  // Local to this device (not synced) — an unattended kiosk display
  // should stay in kiosk mode across app/device restarts without anyone
  // needing to walk over and re-enable it.
  static const String _kioskModePrefKey = 'kiosk_mode_active';
  bool _kioskModeActive = false;

  // The Exit button starts full-size (icon + label) so it's obvious what
  // it does, then auto-collapses to an icon-only button shortly after —
  // it's meant to stay out of the way on an otherwise-idle public
  // display, not sit there as a big permanent button.
  bool _kioskExitButtonExpanded = true;
  Timer? _kioskExitShrinkTimer;

  void _armKioskExitShrinkTimer() {
    _kioskExitShrinkTimer?.cancel();
    _kioskExitButtonExpanded = true;
    _kioskExitShrinkTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _kioskExitButtonExpanded = false);
    });
  }

  bool get _hasUnseenFeedItems => _events.any(
      (event) => event.createdAt.millisecondsSinceEpoch > _feedLastSeenMillis);

  /// Stands in for [_chatActivity] in a guest session, which has no chat.
  static final Listenable _noChatActivity = ChangeNotifier();

  /// The Chats page is for a real signed-in session only — a guest or kiosk
  /// session has no one to chat as.
  bool get _canOpenChats =>
      _chatActivity != null && _currentUserId != null && !_isReadOnlySession;

  int get _unreadChatCount =>
      _canOpenChats ? _chatActivity!.unreadChatCount(_events) : 0;

  CalendarFormat get _calendarFormat => _viewMode == _CalendarViewMode.week
      ? CalendarFormat.week
      : CalendarFormat.month;

  bool _passesTypeFilter(BarangayEvent event) =>
      _matchesTypeFilter(_typeFilters, event) && _passesGroupFilter(event);

  /// Whether [event] matches the single picked tab in [filters] (see
  /// [_toggleTypeFilter]) — an event type ('public'/'shared'/'personal'),
  /// a calendar (`cal:<id>`, see [calendarValue]), or nothing (All). A
  /// calendar's events only match their own calendar's tab, never Public.
  bool _matchesTypeFilter(Set<String> filters, BarangayEvent event) {
    if (filters.isEmpty) return true;
    final value = filters.first;
    final calendarId = calendarIdFromValue(value);
    if (calendarId != null) {
      return event.eventType == EventType.calendar && event.calendarId == calendarId;
    }
    return value == event.eventType;
  }

  void _onCalendarsChanged(List<EventCalendar> calendars) {
    if (!mounted) return;
    final activeValues = calendars.map((c) => calendarValue(c.id)).toSet();
    bool stale(String value) => calendarIdFromValue(value) != null && !activeValues.contains(value);
    setState(() {
      _calendars = calendars;
      // A calendar archived/deleted while its tab was picked falls back to
      // All, instead of leaving a filter nobody can see or turn off.
      _typeFilters.removeWhere(stale);
      _feedTypeFilters.removeWhere(stale);
    });
    unawaited(_loadMyCalendarIds());
  }

  /// Refreshes which calendars this user handles — on every calendar
  /// change, and right before Add/Edit Event opens, so a handler the
  /// superadmin just assigned can post without restarting the app.
  Future<void> _loadMyCalendarIds() async {
    if (widget.authService == null) return;
    try {
      final ids = await widget.eventRepository.listMyCalendarIds();
      if (mounted) setState(() => _myCalendarIds = ids);
    } catch (_) {
      // Calendars not set up yet — nothing to post to.
    }
  }

  /// Active calendars this user may post to (see [_myCalendarIds]).
  List<EventCalendar> get _handledCalendars =>
      _calendars.where((c) => _myCalendarIds.contains(c.id)).toList();

  EventCalendar? _calendarFor(BarangayEvent event) {
    final id = event.calendarId;
    if (id == null) return null;
    for (final calendar in _calendars) {
      if (calendar.id == id) return calendar;
    }
    return null;
  }

  /// Narrows Group events down to the specific groups picked in the Group
  /// filter chip's checkbox picker — a no-op for every other event type,
  /// and a no-op entirely while [_selectedGroupIds] is empty (nothing
  /// explicitly excluded yet, i.e. "show every joined group").
  bool _passesGroupFilter(BarangayEvent event) {
    if (event.eventType != EventType.shared) return true;
    if (_selectedGroupIds.isEmpty) return true;
    return event.groupId != null && _selectedGroupIds.contains(event.groupId);
  }

  /// Independent from the Feed tab's own search — matches [_typeFilters]'
  /// existing "don't share filter state across tabs" convention.
  bool _passesCalendarSearch(BarangayEvent event) {
    final query = _calendarSearchQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    final haystack = [
      event.title,
      event.location,
      event.description,
      event.creatorLabel ?? '',
      event.groupName ?? '',
      event.calendarName ?? '',
    ].join(' ').toLowerCase();
    return haystack.contains(query);
  }

  List<BarangayEvent> _getEventsForDay(DateTime day) {
    final events = _events
        .where((event) => event.occursOnDay(day))
        .where(_passesTypeFilter)
        .where(_passesCalendarSearch)
        .toList();
    events.sort((a, b) {
      final aStart = a.startTime;
      final bStart = b.startTime;
      return aStart.compareTo(bStart);
    });
    return events;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_checkForUpdates(showDialogWhenAvailable: true));
    unawaited(_loadUserProfile());
    unawaited(_loadFeedLastSeen());
    unawaited(_initializePushNotifications());
    unawaited(_loadKioskModeState().then((_) => _showWhatsNewAfterUpdate()));
    if (widget.authService != null) {
      _chatActivity = EventChatActivity(
        repository: widget.eventRepository,
        currentUserId: _currentUserId,
      );
      unawaited(_chatActivity!.start());
    }
    if (_isGuestMode) _armGuestExitShrinkTimer();
    WidgetsBinding.instance.addObserver(this);
    _eventSubscription = _listenToEvents();
    _groupMembershipSubscription = _listenToGroupMemberships();
    _calendarSubscription = widget.eventRepository.watchEventCalendars().listen(
      _onCalendarsChanged,
      // Calendars not set up on the server yet — the built-in tabs still work.
      onError: (_) {},
    );
  }

  /// Null for a guest/kiosk-without-account session (no `_currentUserId`
  /// to filter by) — group membership realtime tracking only makes sense
  /// for a real signed-in account. Routed through `widget.eventRepository`
  /// (see `EventRepository.watchMyGroupMemberships`), not a direct
  /// `Supabase.instance` call, so this also works against
  /// `MemoryEventRepository` in widget tests.
  StreamSubscription<void>? _listenToGroupMemberships() {
    final userId = _currentUserId;
    if (userId == null) return null;

    return widget.eventRepository.watchMyGroupMemberships(userId).listen((_) {
      if (mounted) _resubscribeEvents();
    });
  }

  Future<void> _loadKioskModeState() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final active = prefs.getBool(_kioskModePrefKey) ?? false;
    if (active) {
      _armKioskExitShrinkTimer();
      setState(() => _kioskModeActive = active);
      unawaited(_applyKioskWindowChrome(active));
    }
  }

  /// Once after the app is updated: "What's new in version X", from the
  /// hand-written notes bundled with the app (assets/whats_new.md). Skipped
  /// on a kiosk display, which nobody is there to dismiss.
  Future<void> _showWhatsNewAfterUpdate() async {
    if (!mounted || _kioskModeActive) return;
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final installed = info.installTime;
      final updated = info.updateTime;
      await showWhatsNewAfterUpdateIfNeeded(
        context,
        info.version,
        updatedSinceInstall:
            installed != null && updated != null && updated.difference(installed) > const Duration(minutes: 1),
      );
    } catch (_) {
      // Version unavailable (e.g. tests) — nothing to compare against.
    }
  }

  Future<void> _setKioskModeActive(bool active) async {
    if (active) {
      _armKioskExitShrinkTimer();
    } else {
      _kioskExitShrinkTimer?.cancel();
    }
    setState(() => _kioskModeActive = active);
    unawaited(_applyKioskWindowChrome(active));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kioskModePrefKey, active);
  }

  /// Prompts for the 4-digit exit passcode before actually leaving Kiosk
  /// Mode — a bit of friction so a passerby at an unattended public kiosk
  /// can't casually back out of it with a single tap. Falls back to
  /// exiting directly if there's somehow no signed-in account to verify
  /// against (shouldn't normally happen — kiosk mode can only ever be
  /// enabled by a signed-in isKioskAccount user in the first place — but
  /// this avoids a null-assertion crash if it ever did).
  Future<void> _confirmKioskExit() async {
    final authService = widget.authService;
    if (authService == null) {
      unawaited(_setKioskModeActive(false));
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final keypadKey = GlobalKey<NumericKeypadState>();
    String? errorText;
    var confirmed = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: EdgeInsets.fromLTRB(
                  24, 24, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.kioskExitPasscodeTitle,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.kioskExitPasscodeSubtitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 20),
                  NumericKeypad(
                    key: keypadKey,
                    errorText: errorText,
                    onCompleted: (passcode) async {
                      try {
                        final correct =
                            await authService.verifyKioskPasscode(passcode);
                        if (correct) {
                          confirmed = true;
                          if (sheetContext.mounted) Navigator.pop(sheetContext);
                        } else {
                          setSheetState(
                              () => errorText = l10n.kioskExitPasscodeWrong);
                          keypadKey.currentState?.clear();
                        }
                      } catch (error) {
                        setSheetState(() => errorText = error
                            .toString()
                            .replaceFirst('Exception: ', ''));
                        keypadKey.currentState?.clear();
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (confirmed) {
      unawaited(_setKioskModeActive(false));
    }
  }

  /// Drops the OS window's title bar/min/max/close chrome and goes
  /// fullscreen while Kiosk Mode is on — this is a public unattended
  /// display, so there's nothing for that chrome to do, and the in-app
  /// Exit Kiosk Mode button is the only way out. Windows desktop only;
  /// on every other platform (including the Android build this ships on)
  /// there's no OS window to touch.
  Future<void> _applyKioskWindowChrome(bool kiosk) async {
    if (!_isWindowManagerSupported) return;
    await windowManager.setFullScreen(kiosk);
  }

  Future<void> _initializePushNotifications() async {
    if (widget.authService == null) return;
    try {
      await widget.pushNotificationService.initialize(
        onAppUpdateAvailable: () => unawaited(_checkForUpdates()),
        onEventReminder: _handleReminderPush,
        onNotificationTapped: (eventId) => unawaited(_openEventById(eventId)),
        onChatMessage: _handleChatPush,
        onChatNotificationTapped: (eventId) => unawaited(_openChatById(eventId)),
        isChatOpen: (eventId) => _chatActivity?.openChatEventId == eventId,
      );
    } catch (_) {
      // Firebase not configured yet, or the user denied the permission —
      // either way the app should keep working without push notifications.
    }
    await _syncPushTopics();
  }

  Future<void> _syncPushTopics() async {
    if (widget.authService == null) return;
    try {
      final groups = await widget.eventRepository.listMyGroups();
      if (mounted) {
        setState(() {
          _adminGroupIds
            ..clear()
            ..addAll(groups.where((group) => group.isAdmin).map((group) => group.id));
          _myGroups = groups;
          // Drop any picked group that's no longer joined (left the group,
          // or it was deleted) — leaving it in would either silently keep
          // hiding a group's events for no visible reason, or, if it was
          // the only one left checked, look like "every group is hidden"
          // with no way to tell why.
          final joinedIds = groups.map((group) => group.id).toSet();
          _selectedGroupIds.removeWhere((id) => !joinedIds.contains(id));
        });
      }
      await widget.pushNotificationService.syncTopics(
        groups.map((group) => group.id).toList(),
      );
      await widget.pushNotificationService.syncUserTopic(_currentUserId);
    } catch (_) {
      // Non-critical — a failed topic sync shouldn't block the calendar.
    }
  }

  Future<void> _loadFeedLastSeen() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _feedLastSeenMillis = prefs.getInt(_feedLastSeenKey) ?? 0;
      _feedNewThreshold = _feedLastSeenMillis;
      _feedSort = _FeedSort.values.asNameMap()[prefs.getString(_feedSortKey)] ??
          _FeedSort.newest;
    });
  }

  Future<void> _markFeedSeen() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() => _feedLastSeenMillis = now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_feedLastSeenKey, now);
  }

  StreamSubscription<List<BarangayEvent>> _listenToEvents() {
    return widget.eventRepository.watchAllEvents().listen((events) {
      if (!mounted) return;
      if (_eventsLoaded) _detectNewlyPostedEvents(previous: _events, incoming: events);
      setState(() {
        _events = events;
        _eventsLoaded = true;
      });
    });
  }

  /// Flags events worth a "new event posted" banner — genuinely new to this
  /// client's view (not just "an old event I can now see," e.g. right after
  /// joining a group with months of history), recently created (not an old
  /// event resurfacing for some other reason), and not the current user's
  /// own post (that already gets the "Added..." confirmation elsewhere).
  void _detectNewlyPostedEvents({
    required List<BarangayEvent> previous,
    required List<BarangayEvent> incoming,
  }) {
    final previousIds = previous.map((event) => event.id).toSet();
    // The dates of an event on several dates arrive one save at a time; a
    // date of a series already on screen isn't a new event.
    final previousHomeIds = previous.map((event) => event.homeId).toSet();
    final userId = _currentUserId;
    final now = DateTime.now();
    final freshlyPosted = _oneCardPerSeries(incoming.where((event) {
      if (previousIds.contains(event.id) || previousHomeIds.contains(event.homeId)) return false;
      if (userId != null && event.createdById == userId) return false;
      return now.difference(event.createdAt) < const Duration(minutes: 2);
    }).toList());

    if (freshlyPosted.isEmpty) return;

    _enqueueNewEventNotice(freshlyPosted.length == 1
        ? _NewEventNotice.single(freshlyPosted.first)
        : _NewEventNotice.multiple(freshlyPosted.length));
  }

  /// Foreground handler for a `user-<uid>` reminder push (see
  /// send-event-reminders and PushNotificationService.onEventReminder) —
  /// shows the same toast used for freshly-posted events, since a
  /// reminder deserves the same "surface it now, dismiss it soon" in-app
  /// treatment as a system notification banner already gets. The event
  /// may not be in `_events` yet (e.g. a stream hiccup) — the banner
  /// still shows with a generic look via _buildNewEventBanner, it just
  /// can't open the event detail sheet on tap.
  void _handleReminderPush(String eventId) {
    BarangayEvent? event;
    for (final candidate in _events) {
      if (candidate.id == eventId) {
        event = candidate;
        break;
      }
    }
    _enqueueNewEventNotice(_NewEventNotice.reminder(event));
  }

  /// Foreground handler for a chat push (see send-chat-notification and
  /// PushNotificationService.onChatMessage) — the same toast as new events
  /// and reminders, in a chat style, and a refresh so the event's chat
  /// indicator lights up right away. Never called for the chat that's
  /// already open (the push service checks isChatOpen first).
  void _handleChatPush(ChatPushMessage message) {
    unawaited(_chatActivity?.refresh());
    if (_isReadOnlySession) return;
    BarangayEvent? event;
    for (final candidate in _events) {
      if (candidate.id == message.eventId) {
        event = candidate;
        break;
      }
    }
    _enqueueNewEventNotice(_NewEventNotice.chat(event, message));
  }

  /// Whether [event] has a chat this session can open: public and group
  /// events only (a personal event has no one else to talk to), and not
  /// in a read-only kiosk/guest session, which has no one to post as.
  bool _canChatAbout(BarangayEvent event) =>
      _currentUserId != null && !_isReadOnlySession && event.eventType != EventType.personal;

  /// Opens [event]'s chat page directly — from its card's chat indicator,
  /// a chat toast, or a tapped chat notification.
  Future<void> _openEventChat(BarangayEvent event) async {
    final userId = _currentUserId;
    if (userId == null || !_canChatAbout(event)) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EventChatPage(
          event: event,
          repository: widget.eventRepository,
          currentUserId: userId,
          canModerate: event.createdById == userId || _isStaffAdmin,
          activity: _chatActivity,
        ),
      ),
    );
  }

  /// [_openEventChat] by id, for a tapped chat notification — same lookup
  /// as [_openEventById].
  Future<void> _openChatById(String eventId) async {
    BarangayEvent? event;
    for (final candidate in _events) {
      if (candidate.id == eventId) {
        event = candidate;
        break;
      }
    }
    event ??= await widget.eventRepository.getEventById(eventId);
    if (event == null || !mounted) return;
    // Already reading it (e.g. the tap landed while that chat was open).
    if (_chatActivity?.openChatEventId == eventId) return;
    await _openEventChat(event);
  }

  /// The event [_openEventById] is opening or showing, until its sheet
  /// closes — a second tap for it (or the same tap delivered twice) is
  /// ignored instead of stacking another copy of the sheet on top.
  String? _notificationEventId;

  /// Opens [eventId]'s detail sheet in response to a tapped push
  /// notification (see PushNotificationService.onNotificationTapped) —
  /// checks the already-loaded [_events] list first (the common case,
  /// no round-trip needed), then falls back to a direct repository fetch
  /// for an event not yet in that list (e.g. a cold-started app whose
  /// event stream hasn't emitted yet).
  Future<void> _openEventById(String eventId) async {
    if (_notificationEventId == eventId) return;
    _notificationEventId = eventId;
    try {
      BarangayEvent? event;
      for (final candidate in _events) {
        if (candidate.id == eventId) {
          event = candidate;
          break;
        }
      }
      event ??= await widget.eventRepository.getEventById(eventId);
      if (event == null || !mounted) return;
      await _showEventDetails(event);
    } finally {
      if (_notificationEventId == eventId) _notificationEventId = null;
    }
  }

  void _enqueueNewEventNotice(_NewEventNotice notice) {
    if (_activeNewEventNotice == null) {
      setState(() => _activeNewEventNotice = notice);
      _scheduleNewEventNoticeDismiss();
    } else {
      _newEventQueue.add(notice);
    }
  }

  void _scheduleNewEventNoticeDismiss() {
    _newEventNoticeTimer?.cancel();
    _newEventNoticeTimer = Timer(const Duration(seconds: 5), _advanceNewEventNotice);
  }

  void _advanceNewEventNotice() {
    if (!mounted) return;
    setState(() {
      _activeNewEventNotice = _newEventQueue.isEmpty ? null : _newEventQueue.removeAt(0);
    });
    if (_activeNewEventNotice != null) _scheduleNewEventNoticeDismiss();
  }

  void _dismissNewEventNotice() {
    _newEventNoticeTimer?.cancel();
    _advanceNewEventNotice();
  }

  Widget _buildLoadingPanel() {
    return const GlassPanel(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: SizedBox(
            height: 22,
            width: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
    );
  }

  /// Re-opens the event stream, e.g. after joining a shared calendar makes
  /// more events visible to this user.
  void _resubscribeEvents() {
    unawaited(_eventSubscription.cancel());
    _eventSubscription = _listenToEvents();
    unawaited(_syncPushTopics());
  }

  /// Pull-to-refresh for the Calendar and Feed tabs. Events already stream
  /// in live, so there's nothing stale to actually fetch — this
  /// re-subscribes (cheap insurance against a stalled stream) and holds
  /// the indicator up briefly so the gesture still feels like it did
  /// something, matching the Groups tab's own pull-to-refresh.
  Future<void> _refreshEvents() async {
    _resubscribeEvents();
    unawaited(_chatActivity?.refresh());
    await Future.delayed(const Duration(milliseconds: 400));
  }

  Future<void> _loadUserProfile() async {
    final authService = widget.authService;
    if (authService == null) return;

    AppUserProfile? profile;
    if (authService is SupabaseAuthService) {
      profile = await authService.fetchUserProfile();
    } else {
      profile = authService.currentUser;
    }

    if (!mounted) return;
    if (profile != null) _chatActivity?.currentUserId = profile.id;
    setState(() {
      _userProfile = profile;
      // Seed the Group filter from the account's synced preference (see
      // AppUserProfile.calendarGroupFilterIds) — only on this initial load,
      // not on every rebuild, so a filter change made moments after sign-in
      // (before this async fetch resolves) isn't clobbered.
      if (profile != null) {
        _selectedGroupIds
          ..clear()
          ..addAll(profile.calendarGroupFilterIds);
        _filterTabOrder = profile.filterTabOrder;
      }
      // The Groups tab can disappear out from under the currently-selected
      // index once the real role loads (it defaults to showing Groups
      // until proven otherwise — see _showGroupsTab) — land on Profile
      // instead of silently showing the wrong tab or, worse, an
      // out-of-range IndexedStack index.
      if (!_showGroupsTab && _selectedTab >= 2) {
        _selectedTab = _profileTabIndex;
      }
    });
  }

  /// Back in the app while offline (e.g. walked back into signal): try the
  /// server now instead of waiting for the next automatic retry.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(widget.themeController.refreshSeasonConfig());
    if (state == AppLifecycleState.resumed && widget.eventRepository.syncStatus.value.offline) {
      _resubscribeEvents();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_eventSubscription.cancel());
    unawaited(_groupMembershipSubscription?.cancel());
    unawaited(_calendarSubscription?.cancel());
    _chatActivity?.dispose();
    _newEventNoticeTimer?.cancel();
    _kioskExitShrinkTimer?.cancel();
    _guestExitShrinkTimer?.cancel();
    _feedSearchController.dispose();
    _calendarSearchController.dispose();
    super.dispose();
  }

  Future<void> _checkForUpdates({bool showDialogWhenAvailable = false}) async {
    final updateService = widget.updateService;
    if (updateService == null || _checkingForUpdate) return;

    setState(() => _checkingForUpdate = true);

    try {
      final update = await updateService.checkForUpdate();
      if (!mounted) return;

      setState(() {
        _availableUpdate = update;
      });

      if (update != null && showDialogWhenAvailable) {
        _showUpdateDialog(update);
      }
    } catch (e) {
      // Kept plain instead of surfacing `e` to end users, but printed here
      // so running the .exe from a console (see main.cpp's AttachConsole)
      // shows the real reason — e.g. network/proxy/firewall blocking
      // calendar.bongabong.gov.ph — on a machine where the update check
      // silently fails.
      debugPrint('Update check failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not check for app updates right now.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _checkingForUpdate = false);
      }
    }
  }

  void _showUpdateDialog(AppUpdateInfo update) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update available'),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Version ${update.latestVersion} is ready. Install it over this app to keep your data and settings.',
                ),
                if (update.whatsNew.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    AppLocalizations.of(context)!.whatsNewInVersion(update.latestVersion),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  WhatsNewList(key: const Key('update-dialog-whats-new'), items: update.whatsNew),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Later'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              unawaited(_openUpdate(update));
            },
            icon: const Icon(Icons.system_update_alt),
            label: const Text('Update'),
          ),
        ],
      ),
    );
  }

  Future<void> _openUpdate(AppUpdateInfo update) async {
    final updateService = widget.updateService;
    if (updateService == null) return;
    await showUpdateDownloadDialog(context, updateService, update);
  }

  Future<void> _callNumber(String number) async {
    final l10n = AppLocalizations.of(context)!;
    final uri = Uri.parse('tel:$number');
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.callLinkError)),
      );
    }
  }

  void _handleTabSelected(int index) {
    if (index == _selectedTab) return;
    setState(() => _selectedTab = index);
    if (index == 1) {
      // Entering the feed: keep NEW pills relative to the previous visit,
      // then persist "seen now" so the tab dot clears.
      _feedNewThreshold = _feedLastSeenMillis;
      unawaited(_markFeedSeen());
    }
  }

  /// Full-screen, unattended-display mode: calendar + upcoming events
  /// only — no Add Event FAB, no tab bar, no menu. The exit button is the
  /// only way back; nothing else on this screen is tappable into the
  /// rest of the app. See _buildHeader's own `kiosk` flag for why the
  /// avatar/enable-button are suppressed while this is showing.
  Widget _buildKioskScaffold() {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          const Positioned.fill(child: LiquidGlassBackdrop()),
          SafeArea(
            child: Column(
              children: [
                _buildOfflineBar(roomOnRight: true),
                Expanded(child: _buildCalendarTab(kiosk: true)),
              ],
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
                alignment: Alignment.centerRight,
                child: _kioskExitButtonExpanded
                    ? FilledButton.icon(
                        onPressed: () => unawaited(_confirmKioskExit()),
                        icon: const FaIcon(FontAwesomeIcons.arrowRightFromBracket, size: 14),
                        label: Text(l10n.exitKioskModeButton),
                      )
                    : FilledButton(
                        onPressed: () => unawaited(_confirmKioskExit()),
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          padding: const EdgeInsets.all(14),
                        ),
                        child: const FaIcon(FontAwesomeIcons.arrowRightFromBracket, size: 16),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// True for a Guest session (see [GuestShell]) — distinguished from a
  /// merely-not-yet-loaded `authService` by also requiring
  /// [CalendarScreen.onExitGuestMode], which only [GuestShell] ever sets.
  bool get _isGuestMode =>
      widget.authService == null && widget.onExitGuestMode != null;

  /// True for either read-only mode (kiosk or guest) — anywhere content
  /// creation/editing should be hidden regardless of which one it is.
  bool get _isReadOnlySession => _kioskModeActive || _isGuestMode;

  // Same "starts full-size, auto-collapses to icon-only shortly after" idea
  // as the kiosk Exit button (_kioskExitButtonExpanded/
  // _armKioskExitShrinkTimer) — a separate bool/timer pair rather than
  // reusing those, since kiosk and guest are independent, never-both-true
  // states with their own arm points (see initState/dispose).
  bool _guestExitButtonExpanded = true;
  Timer? _guestExitShrinkTimer;

  void _armGuestExitShrinkTimer() {
    _guestExitShrinkTimer?.cancel();
    _guestExitButtonExpanded = true;
    _guestExitShrinkTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _guestExitButtonExpanded = false);
    });
  }

  /// Read-only calendar view for an anonymous Guest — a sibling of
  /// [_buildKioskScaffold] (same "calendar tab only, no tab bar/FAB" shape,
  /// server-side already restricted to public events regardless of this
  /// UI — see [GuestShell]'s doc comment, and the same auto-collapsing
  /// button behavior), but the button itself goes back to [WelcomeScreen]
  /// (the Guest/Register-Login choice) rather than exiting a device-wide
  /// kiosk mode.
  Widget _buildGuestScaffold() {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          const Positioned.fill(child: LiquidGlassBackdrop()),
          SafeArea(
            child: Column(
              children: [
                _buildOfflineBar(roomOnRight: true),
                Expanded(child: _buildCalendarTab()),
              ],
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
                alignment: Alignment.centerRight,
                child: _guestExitButtonExpanded
                    ? FilledButton.icon(
                        key: const Key('guest-register-login-button'),
                        onPressed: widget.onExitGuestMode,
                        icon: const FaIcon(FontAwesomeIcons.rightToBracket, size: 14),
                        label: Text(l10n.guestRegisterLoginButton),
                      )
                    : FilledButton(
                        key: const Key('guest-register-login-button'),
                        onPressed: widget.onExitGuestMode,
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          padding: const EdgeInsets.all(14),
                        ),
                        child: const FaIcon(FontAwesomeIcons.rightToBracket, size: 16),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_kioskModeActive) return _buildKioskScaffold();
    if (_isGuestMode) return _buildGuestScaffold();

    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      extendBody: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      // Offset above the floating LiquidTabBar (bottom:20 + its own
      // height) — Scaffold's normal FAB placement doesn't know about that
      // bar since it's a manually-positioned Stack child, not a real
      // bottomNavigationBar.
      floatingActionButton: _selectedTab == 0
          ? Padding(
              padding: const EdgeInsets.only(bottom: 90),
              child: FloatingActionButton.extended(
                key: const Key('calendar-add-event-fab'),
                onPressed: () => unawaited(_openAddEvent()),
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                icon: FaIcon(FontAwesomeIcons.plus, size: 16, color: colorScheme.onPrimary),
                label: Text(l10n.addEventButton, style: TextStyle(color: colorScheme.onPrimary)),
              ),
            )
          : null,
      body: Stack(
        children: [
          const Positioned.fill(child: LiquidGlassBackdrop()),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (_availableUpdate != null)
                  _buildUpdateBanner(_availableUpdate!),
                if (widget.pushNotificationService case final WebPushNotificationService webPush)
                  WebPushCard(service: webPush, compact: true),
                _buildOfflineBar(),
                _buildNewEventNoticeSlot(),
                Expanded(
                  child: AnimatedTabStack(
                    index: _selectedTab,
                    children: [
                      _buildCalendarTab(),
                      _buildFeedTab(),
                      if (_showGroupsTab)
                        GroupsTab(
                          eventRepository: widget.eventRepository,
                          currentUserId: _currentUserId,
                          canCreateGroups: _canCreateGroups,
                          canManageGroups: _canManageGroups,
                          onGroupsChanged: _resubscribeEvents,
                        ),
                      if (widget.authService != null)
                        ProfileTab(
                          authService: widget.authService!,
                          themeController: widget.themeController,
                          onProfileSaved: () => unawaited(_loadUserProfile()),
                          updateService: widget.updateService,
                          eventRepository: widget.eventRepository,
                        )
                      else
                        const SizedBox.shrink(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 20,
            child: SafeArea(
              top: false,
              // Rebuilt on chat activity too: an unread chat also dots the
              // Feed tab, where the Chats button lives.
              child: ListenableBuilder(
                listenable: _chatActivity ?? _noChatActivity,
                builder: (context, _) => LiquidTabBar(
                  items: [
                    (icon: FontAwesomeIcons.calendarDays, label: l10n.tabCalendar),
                    (icon: FontAwesomeIcons.newspaper, label: l10n.tabFeed),
                    if (_showGroupsTab)
                      (icon: FontAwesomeIcons.peopleGroup, label: l10n.tabGroups),
                    (icon: FontAwesomeIcons.user, label: l10n.tabProfile),
                  ],
                  selectedIndex: _selectedTab,
                  onSelect: _handleTabSelected,
                  dotIndices: {
                    if (_hasUnseenFeedItems || _unreadChatCount > 0) 1,
                    if (_availableUpdate != null) _profileTabIndex,
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the full-day view for [date] — its own event list, with its own
  /// Add button too. Also updates [_selectedDay]/[_focusedDay] so the
  /// calendar grid/inline day preview reflect the tapped day when the user
  /// returns.
  Future<void> _openDayDetail(DateTime date) async {
    setState(() {
      _selectedDay = date;
      _focusedDay = date;
    });
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DayDetailPage(
          date: date,
          eventRepository: widget.eventRepository,
          creatorProfile: _userProfile ?? widget.authService?.currentUser,
          buildEventCard: _buildEventCard,
          // Guests get the same read-only treatment as kiosk mode here —
          // _kioskModeActive alone would miss guests entirely, since kiosk
          // and guest are separate, independent flags (see
          // _isReadOnlySession).
          kiosk: _isReadOnlySession,
          eventFilter: (event) => _passesTypeFilter(event) && _passesCalendarSearch(event),
          handledCalendars: _handledCalendars,
        ),
      ),
    );
  }

  /// Add Event button on the main Calendar page itself — clamps forward to
  /// today if the user had navigated to a past month before tapping it, so
  /// the picker never opens with a past date pre-selected.
  Future<void> _openAddEvent() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var initialDate = _selectedDay ?? _focusedDay;
    if (initialDate.isBefore(today)) {
      initialDate = today;
    }
    setState(() {
      _selectedDay = initialDate;
      _focusedDay = initialDate;
    });

    List<BarangayGroup> myGroups = const [];
    try {
      myGroups = await widget.eventRepository.listMyGroups();
    } catch (_) {
      // Groups unavailable (e.g. migration not run) — Add Event still works
      // for public/personal events.
    }
    List<LguLocation> lguLocations = const [];
    try {
      lguLocations = await widget.eventRepository.listLguLocations();
    } catch (_) {
      // Falls back to a plain text field — see AddEventPage.lguLocations.
    }
    await _loadMyCalendarIds();
    if (!mounted) return;

    final result = await Navigator.of(context).push<AddEventResult>(
      MaterialPageRoute(
        builder: (_) => AddEventPage(
          eventRepository: widget.eventRepository,
          myGroups: myGroups,
          lguLocations: lguLocations,
          handledCalendars: _handledCalendars,
          initialDate: initialDate,
          creatorProfile: _userProfile ?? widget.authService?.currentUser,
          findOverlappingEvents: (location, date, start, end) =>
              findOverlappingEvents(_events, location, date, start, end),
          suggestFreeSlot: (location, date, start, end) =>
              suggestFreeSlot(_events, location, date, start, end),
        ),
      ),
    );
    // No manual merge needed for the list itself — the live watchAllEvents()
    // subscription already picks up the newly saved event.
    if (result != null && mounted) {
      setState(() {
        _selectedDay = result.date;
        _focusedDay = result.date;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result.groupName != null ? 'Added "${result.title}" to ${result.groupName}' : 'Added "${result.title}" to the calendar'}'
            '${result.dateCount > 1 ? ' on ${result.dateCount} dates' : ''}.',
          ),
        ),
      );
    }
  }

  /// Edit an existing event — creator, or (for a Group event) an admin of
  /// the group it's posted to. Reuses AddEventPage in edit mode, pre-filled.
  Future<void> _openEditEvent(BarangayEvent event) async {
    // An event on several dates: edit just this date, or all of them.
    var seriesSiblings = const <BarangayEvent>[];
    final dates = _seriesDates(event);
    if (dates.length > 1) {
      final allDates = await _askSeriesScope(event, dates.length, delete: false);
      if (allDates == null || !mounted) return;
      if (allDates) seriesSiblings = dates.where((date) => date.id != event.id).toList();
    }

    List<BarangayGroup> myGroups = const [];
    try {
      myGroups = await widget.eventRepository.listMyGroups();
    } catch (_) {
      // Groups unavailable (e.g. migration not run) — editing a
      // Public/Personal event still works.
    }
    List<LguLocation> lguLocations = const [];
    try {
      lguLocations = await widget.eventRepository.listLguLocations();
    } catch (_) {
      // Falls back to a plain text field — see AddEventPage.lguLocations.
    }
    await _loadMyCalendarIds();
    if (!mounted) return;

    final result = await Navigator.of(context).push<AddEventResult>(
      MaterialPageRoute(
        builder: (_) => AddEventPage(
          eventRepository: widget.eventRepository,
          myGroups: myGroups,
          lguLocations: lguLocations,
          handledCalendars: _handledCalendars,
          initialDate: event.startTime,
          existingEvent: event,
          seriesSiblings: seriesSiblings,
          creatorProfile: _userProfile ?? widget.authService?.currentUser,
          findOverlappingEvents: (location, date, start, end) =>
              findOverlappingEvents(_events, location, date, start, end),
          suggestFreeSlot: (location, date, start, end) =>
              suggestFreeSlot(_events, location, date, start, end),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _selectedDay = result.date;
        _focusedDay = result.date;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Updated "${result.title}".')),
      );
    }
  }

  Widget _buildCalendarSearchField() {
    final l10n = AppLocalizations.of(context)!;
    return TextField(
      key: const Key('calendar-search-field'),
      controller: _calendarSearchController,
      onChanged: (value) => setState(() => _calendarSearchQuery = value),
      decoration: InputDecoration(
        labelText: l10n.calendarSearchLabel,
        hintText: l10n.calendarSearchHint,
        prefixIcon: glassFieldIcon(FontAwesomeIcons.magnifyingGlass, size: 14),
        prefixIconConstraints: glassFieldIconConstraints,
        suffixIcon: _calendarSearchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: l10n.clearSearch,
                icon: const FaIcon(FontAwesomeIcons.xmark, size: 14),
                onPressed: () {
                  _calendarSearchController.clear();
                  setState(() => _calendarSearchQuery = '');
                },
              ),
      ),
    );
  }

  Widget _buildCalendarTab({bool kiosk = false}) {
    return RefreshIndicator(
      onRefresh: _refreshEvents,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 130),
        children: [
          _buildHeader(kiosk: kiosk),
          const SizedBox(height: 18),
          const SeasonHero(),
          _buildCalendarSearchField(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Center(child: _buildViewToggle())),
              // Guest has no Profile tab (no tab bar at all — see
              // _buildGuestScaffold), so this is its only way to reach
              // Theme/Language settings. Kiosk mode and signed-in accounts
              // already have their own entry points and don't need this.
              if (_isGuestMode)
                IconButton(
                  key: const Key('guest-settings-button'),
                  tooltip: AppLocalizations.of(context)!.settingsTitle,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          SettingsPage(themeController: widget.themeController),
                    ),
                  ),
                  icon: const FaIcon(FontAwesomeIcons.gear, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (!_isGuestMode) ...[
            _buildTypeFilterChips(_typeFilters, keyPrefix: 'calendar'),
            const SizedBox(height: 14),
          ],
          if (_viewMode == _CalendarViewMode.list) ...[
            Center(child: _buildListSubModeToggle()),
            const SizedBox(height: 14),
            if (_listSubMode == _ListSubMode.byMonth) ...[
              _buildMonthNav(),
              const SizedBox(height: 14),
              ..._buildMonthListSections(),
            ] else ...[
              _buildUpcomingSortBar(),
              const SizedBox(height: 10),
              ..._buildUpcomingListSections(),
            ],
          ] else if (_viewMode == _CalendarViewMode.day) ...[
            _buildDayNav(),
            const SizedBox(height: 14),
            DayTimelineView(
              day: _selectedDay ?? _focusedDay,
              events: _getEventsForDay(_selectedDay ?? _focusedDay),
              tintForEvent: (event) => colorForKey(event.colorKey) ?? _getEventTint(event.title),
              iconForEvent: (event) => _getEventIcon(event.title),
              onEventTap: _showEventDetails,
            ),
          ] else ...[
            ListenableBuilder(
              listenable: widget.themeController,
              builder: (context, _) => _buildCalendar(),
            ),
            const SizedBox(height: 22),
            _buildUpcomingHeader(),
            const SizedBox(height: 12),
            ..._buildUpcomingEventCards(),
          ],
        ],
      ),
    );
  }

  /// Lets [_showCalendarStyleMenu] anchor its menu under the tapped tab.
  final GlobalKey _viewToggleKey = GlobalKey();

  /// Month/Week tab label with a small caret while that tab is selected —
  /// the hint that tapping it again offers Dots / Event titles. The caret's
  /// space is kept (invisibly) when unselected, so the tabs don't change
  /// width as the selection moves.
  Widget _gridTabLabel(String text, _CalendarViewMode mode) {
    return _fitTabLabel(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          const SizedBox(width: 3),
          Visibility(
            visible: _viewMode == mode,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: FaIcon(FontAwesomeIcons.caretDown, size: 10, key: Key('calendar-view-caret-${mode.name}')),
          ),
        ],
      ),
    );
  }

  /// Shrinks a tab label slightly instead of overflowing when the tabs are
  /// squeezed (e.g. Guest mode's extra Settings button beside them, or the
  /// longer Filipino labels) — and leaves it untouched when there's room.
  Widget _fitTabLabel(Widget label) => FittedBox(fit: BoxFit.scaleDown, child: label);

  /// The Dots / Event titles choice, anchored under the Month or Week tab
  /// (same setting as Settings > Calendar — it applies to both views).
  Future<void> _showCalendarStyleMenu() async {
    final l10n = AppLocalizations.of(context)!;
    final toggleBox = _viewToggleKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (toggleBox == null || overlay == null) return;

    const segmentCount = 4;
    final segmentWidth = toggleBox.size.width / segmentCount;
    final segmentIndex = _viewMode == _CalendarViewMode.week ? 1 : 0;
    final anchor = toggleBox.localToGlobal(Offset(segmentWidth * segmentIndex, toggleBox.size.height), ancestor: overlay);
    final current = widget.themeController.calendarCellStyle;

    final choice = await showMenu<CalendarCellStyle>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(anchor.dx, anchor.dy + 4, segmentWidth, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        CheckedPopupMenuItem<CalendarCellStyle>(
          key: const Key('calendar-style-dots'),
          value: CalendarCellStyle.dots,
          checked: current == CalendarCellStyle.dots,
          child: Text(l10n.settingsCalendarDots),
        ),
        CheckedPopupMenuItem<CalendarCellStyle>(
          key: const Key('calendar-style-titles'),
          value: CalendarCellStyle.titles,
          checked: current == CalendarCellStyle.titles,
          child: Text(l10n.settingsCalendarTitles),
        ),
      ],
    );
    if (choice != null) await widget.themeController.setCalendarCellStyle(choice);
  }

  Widget _buildViewToggle() {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return SegmentedButton<_CalendarViewMode>(
      key: _viewToggleKey,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        backgroundColor: colorScheme.onSurface.withValues(alpha: 0.06),
        foregroundColor: colorScheme.onSurfaceVariant,
        selectedForegroundColor: colorScheme.onPrimary,
        selectedBackgroundColor: colorScheme.primary.withValues(alpha: 0.4),
        side: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.12)),
      ),
      showSelectedIcon: false,
      segments: [
        ButtonSegment<_CalendarViewMode>(
          value: _CalendarViewMode.month,
          label: _gridTabLabel(l10n.calendarViewMonth, _CalendarViewMode.month),
        ),
        ButtonSegment<_CalendarViewMode>(
          value: _CalendarViewMode.week,
          label: _gridTabLabel(l10n.calendarViewWeek, _CalendarViewMode.week),
        ),
        ButtonSegment<_CalendarViewMode>(
          value: _CalendarViewMode.list,
          label: _fitTabLabel(Text(l10n.calendarViewList)),
        ),
        ButtonSegment<_CalendarViewMode>(
          value: _CalendarViewMode.day,
          label: _fitTabLabel(Text(l10n.calendarViewFull)),
        ),
      ],
      selected: {_viewMode},
      // Lets a tap on the already-selected tab reach onSelectionChanged (as
      // an empty selection) instead of being swallowed — that's how Month
      // and Week open the Dots / Event titles menu.
      emptySelectionAllowed: true,
      onSelectionChanged: (selection) {
        if (selection.isEmpty) {
          if (_viewMode == _CalendarViewMode.month || _viewMode == _CalendarViewMode.week) {
            unawaited(_showCalendarStyleMenu());
          }
          return;
        }
        setState(() {
          _viewMode = selection.first;
        });
      },
    );
  }

  Widget _buildDayNav() {
    final colorScheme = Theme.of(context).colorScheme;
    final day = _selectedDay ?? _focusedDay;
    return GlassPanel(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('day-timeline-prev-day'),
            tooltip: 'Previous day',
            onPressed: () => setState(() {
              final previous = day.subtract(const Duration(days: 1));
              _selectedDay = previous;
              _focusedDay = previous;
            }),
            icon: FaIcon(
              FontAwesomeIcons.chevronLeft,
              size: 15,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: Text(
              _formatDate(day),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
          IconButton(
            key: const Key('day-timeline-next-day'),
            tooltip: 'Next day',
            onPressed: () => setState(() {
              final next = day.add(const Duration(days: 1));
              _selectedDay = next;
              _focusedDay = next;
            }),
            icon: FaIcon(
              FontAwesomeIcons.chevronRight,
              size: 15,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthNav() {
    final colorScheme = Theme.of(context).colorScheme;
    return GlassPanel(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('list-prev-month'),
            tooltip: 'Previous month',
            onPressed: () => setState(() {
              _listMonth = DateTime(_listMonth.year, _listMonth.month - 1);
            }),
            icon: FaIcon(
              FontAwesomeIcons.chevronLeft,
              size: 15,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: Text(
              DateFormat('MMMM yyyy').format(_listMonth),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
          IconButton(
            key: const Key('list-next-month'),
            tooltip: 'Next month',
            onPressed: () => setState(() {
              _listMonth = DateTime(_listMonth.year, _listMonth.month + 1);
            }),
            icon: FaIcon(
              FontAwesomeIcons.chevronRight,
              size: 15,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildMonthListSections() {
    if (!_eventsLoaded) return [_buildLoadingPanel()];

    // Walk every day in the visible month (not just each event's start
    // day) so a multi-day event shows under every day header it spans.
    final daysInMonth =
        DateUtils.getDaysInMonth(_listMonth.year, _listMonth.month);
    final widgets = <Widget>[];

    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime.utc(_listMonth.year, _listMonth.month, day);
      final dayEvents = _events
          .where((event) => event.occursOnDay(date))
          .where(_passesTypeFilter)
          .where(_passesCalendarSearch)
          .toList()
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      if (dayEvents.isEmpty) continue;

      // Tappable day header — opens that day's own full-page view (with its
      // Add button), the same destination as tapping a day on the Month/Week
      // grid. The agenda entries below stay inline exactly as before.
      widgets.add(InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => unawaited(_openDayDetail(date)),
        child: Padding(
          padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 10, bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  DateFormat('EEEE, MMM d').format(date),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              FaIcon(
                FontAwesomeIcons.chevronRight,
                size: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ));
      for (final event in dayEvents) {
        widgets.add(_buildEventCard(event));
        widgets.add(const SizedBox(height: 12));
      }
    }

    if (widgets.isEmpty) {
      return [
        GlassPanel(
          child: Text(
            _calendarSearchQuery.trim().isEmpty
                ? 'No events in ${DateFormat('MMMM yyyy').format(_listMonth)}.'
                : 'No events in ${DateFormat('MMMM yyyy').format(_listMonth)} match your search.',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ];
    }
    return widgets;
  }

  Widget _buildListSubModeToggle() {
    final colorScheme = Theme.of(context).colorScheme;
    return SegmentedButton<_ListSubMode>(
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        backgroundColor: colorScheme.onSurface.withValues(alpha: 0.06),
        foregroundColor: colorScheme.onSurfaceVariant,
        selectedForegroundColor: colorScheme.onPrimary,
        selectedBackgroundColor: colorScheme.primary.withValues(alpha: 0.4),
        side: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.12)),
      ),
      showSelectedIcon: false,
      segments: const [
        ButtonSegment<_ListSubMode>(
          value: _ListSubMode.byMonth,
          label: Text('By Month'),
        ),
        ButtonSegment<_ListSubMode>(
          value: _ListSubMode.upcoming,
          label: Text('Upcoming'),
        ),
      ],
      selected: {_listSubMode},
      onSelectionChanged: (selection) => setState(() => _listSubMode = selection.first),
    );
  }

  Widget _buildUpcomingSortBar() {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            _upcomingAscending ? 'Soonest first' : 'Furthest first',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
        IconButton(
          key: const Key('upcoming-sort-toggle'),
          tooltip: _upcomingAscending
              ? 'Sorted soonest first — tap for furthest first'
              : 'Sorted furthest first — tap for soonest first',
          onPressed: () => setState(() => _upcomingAscending = !_upcomingAscending),
          icon: FaIcon(
            _upcomingAscending
                ? FontAwesomeIcons.arrowDownWideShort
                : FontAwesomeIcons.arrowUpWideShort,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// Flat feed of not-yet-ended events sorted by distance from now (not
  /// grouped by a browsed month like [_buildMonthListSections]) — still
  /// broken into day-header groups since events span many different days,
  /// just following whichever sort order [_upcomingAscending] picks rather
  /// than always chronological-ascending.
  List<Widget> _buildUpcomingListSections() {
    if (!_eventsLoaded) return [_buildLoadingPanel()];

    final now = DateTime.now();
    final events = _events
        .where((event) => event.endTime.isAfter(now))
        .where(_passesTypeFilter)
        .where(_passesCalendarSearch)
        .toList()
      ..sort((a, b) => _upcomingAscending
          ? a.startTime.compareTo(b.startTime)
          : b.startTime.compareTo(a.startTime));

    if (events.isEmpty) {
      return [
        GlassPanel(
          child: Text(
            _calendarSearchQuery.trim().isEmpty
                ? 'No upcoming events right now.'
                : 'No upcoming events match your search.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ];
    }

    final widgets = <Widget>[];
    String? currentLabel;
    for (final event in events) {
      final label = DateFormat('EEEE, MMM d').format(event.startTime);
      if (label != currentLabel) {
        currentLabel = label;
        widgets.add(Padding(
          padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 10, bottom: 8),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ));
      }
      widgets.add(_buildEventCard(event));
      widgets.add(const SizedBox(height: 12));
    }
    return widgets;
  }

  /// Single choice, like tabs: picking a type shows only that type, and
  /// "All" (null) clears the filter. Tapping the active one keeps it.
  void _toggleTypeFilter(Set<String> filters, String? value) {
    setState(() {
      filters.clear();
      if (value != null) filters.add(value);
      // Changing which posts match should always land back on page 1,
      // rather than possibly stranding the user on a now out-of-range page.
      if (identical(filters, _feedTypeFilters)) _feedPage = 0;
    });
  }

  /// Opens the Group filter chip's checkbox picker (only reachable when
  /// [_myGroups] has more than one entry — see [_buildTypeFilterChips]) so
  /// the user can narrow "Group" events down to specific groups instead of
  /// the previous all-or-nothing toggle.
  Future<void> _openGroupFilterPicker() async {
    final l10n = AppLocalizations.of(context)!;
    final groups = _myGroups;
    // The picker always starts from "everything checked" unless the user
    // has previously excluded something specific — [_selectedGroupIds]
    // being empty means "no restriction", not "nothing selected".
    final initial = _selectedGroupIds.isEmpty
        ? groups.map((group) => group.id).toSet()
        : Set<String>.from(_selectedGroupIds);

    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        var selected = initial;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final colorScheme = Theme.of(context).colorScheme;
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.55,
              minChildSize: 0.3,
              maxChildSize: 0.85,
              builder: (context, scrollController) => Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.groupFilterPickerTitle,
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.groupFilterPickerSubtitle,
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const FaIcon(FontAwesomeIcons.xmark),
                            onPressed: () => Navigator.pop(sheetContext),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        itemCount: groups.length,
                        itemBuilder: (context, index) {
                          final group = groups[index];
                          final checked = selected.contains(group.id);
                          return CheckboxListTile(
                            key: Key('group-filter-checkbox-${group.id}'),
                            value: checked,
                            controlAffinity: ListTileControlAffinity.leading,
                            activeColor: colorScheme.primary,
                            title: Text(group.name),
                            onChanged: (value) => setSheetState(() {
                              selected = (value ?? false)
                                  ? {...selected, group.id}
                                  : ({...selected}..remove(group.id));
                            }),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheetContext, selected),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: Text(l10n.groupFilterPickerApply),
                      ),
                    ),
                  ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (result == null || !mounted) return;
    setState(() {
      // Storing the full joined-groups set as an "explicit" selection would
      // also work today, but would then wrongly exclude any group the user
      // joins *after* this — canonicalizing back to empty keeps "every
      // group" meaning exactly that, including ones joined later.
      if (result.length == groups.length) {
        _selectedGroupIds.clear();
      } else {
        _selectedGroupIds
          ..clear()
          ..addAll(result);
      }
    });
    // Synced per-account (like theme/language) so it follows across
    // devices — a no-op for guest/kiosk-without-account (null authService).
    unawaited(widget.authService
        ?.saveCalendarGroupFilter(_selectedGroupIds.toList()));
  }

  /// Shared by the Calendar tab's own [_typeFilters] and the Feed tab's
  /// independent [_feedTypeFilters] — filtering one shouldn't silently
  /// affect what the other shows. [keyPrefix] keeps the two sets of chips
  /// distinguishable in tests: both tabs stay mounted at once (they're
  /// siblings in an `IndexedStack`, not swapped out), so identical labels
  /// like "Personal" exist in both trees simultaneously.
  Widget _buildTypeFilterChips(Set<String> filters,
      {required String keyPrefix}) {
    final l10n = AppLocalizations.of(context)!;
    final options = <({String? value, String label, FaIconData icon, Color? color})>[
      (value: null, label: l10n.eventTypeAll, icon: FontAwesomeIcons.layerGroup, color: null),
      (value: EventType.public, label: l10n.eventTypePublic, icon: FontAwesomeIcons.globe, color: null),
      // Citizens are never members of any group (no Groups tab to join one
      // from — see [[project-event-sharing-model]]), so this chip would
      // always just be a dead end filtering nothing in for them.
      if (_showGroupsTab)
        (
          value: EventType.shared,
          label: l10n.eventTypeGroup,
          icon: FontAwesomeIcons.userGroup,
          color: null,
        ),
      (
        value: EventType.personal,
        label: l10n.eventTypePersonal,
        icon: FontAwesomeIcons.lock,
        color: null,
      ),
      for (final calendar in _calendars)
        (
          value: calendarValue(calendar.id),
          label: calendar.name,
          icon: calendarIcon(calendar.icon),
          color: colorForKey(calendar.colorKey),
        ),
    ];
    // The user's saved order first; tabs it doesn't mention (e.g. a new
    // calendar) keep their default place after those.
    String tabId(String? value) => value ?? 'all';
    int rank(String? value) {
      final index = _filterTabOrder.indexOf(tabId(value));
      return index < 0 ? _filterTabOrder.length : index;
    }
    final defaultIndex = {for (final (i, o) in options.indexed) o.value: i};
    options.sort((a, b) {
      final byRank = rank(a.value).compareTo(rank(b.value));
      return byRank != 0 ? byRank : defaultIndex[a.value]!.compareTo(defaultIndex[b.value]!);
    });
    final colorScheme = Theme.of(context).colorScheme;
    // The per-group checkbox picker only makes sense on the Calendar tab
    // (Feed keeps a simpler all-or-nothing Group filter) and only once
    // there's actually more than one group to choose between.
    final showGroupPicker = keyPrefix == 'calendar' && _myGroups.length > 1;

    // Exactly one chip is active: "All" when no type is picked, otherwise
    // the one picked type (see [_toggleTypeFilter]).
    bool isActive(String? value) =>
        value == null ? filters.isEmpty : filters.contains(value);

    // Long-press a tab and drag it to reorder; saved to the account so the
    // order follows the user to every device.
    return SizedBox(
      height: 18 + MediaQuery.textScalerOf(context).scale(18),
      child: ReorderableListView(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        // Build every tab, not just the visible ones (there are only a few).
        cacheExtent: 2000,
        proxyDecorator: (child, _, __) => Material(type: MaterialType.transparency, child: child),
        onReorderItem: (oldIndex, newIndex) {
          final ids = options.map((o) => tabId(o.value)).toList();
          ids.insert(newIndex, ids.removeAt(oldIndex));
          setState(() => _filterTabOrder = ids);
          unawaited(widget.authService?.saveFilterTabOrder(ids));
        },
        children: [
          for (final (index, option) in options.indexed)
            ReorderableDelayedDragStartListener(
              key: Key('$keyPrefix-filter-tab-${tabId(option.value)}'),
              index: index,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    key: Key('$keyPrefix-filter-${option.value?.replaceFirst(calendarValuePrefix, 'cal-') ?? 'all'}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _toggleTypeFilter(filters, option.value),
                    child: GlassPanel(
                      borderRadius: 999,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      tint: isActive(option.value) ? colorScheme.primary : null,
                      tintAlpha: isActive(option.value) ? 0.22 : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FaIcon(
                            option.icon,
                            size: 12,
                            color: isActive(option.value)
                                ? colorScheme.primary
                                : (option.color ?? colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            option.label,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: isActive(option.value)
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (option.value == EventType.shared && showGroupPicker) ...[
                    InkWell(
                      key: const Key('calendar-filter-group-picker'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: _openGroupFilterPicker,
                      child: GlassPanel(
                        borderRadius: 999,
                        padding: const EdgeInsets.all(8),
                        tint: _selectedGroupIds.isNotEmpty ? colorScheme.primary : null,
                        tintAlpha: _selectedGroupIds.isNotEmpty ? 0.22 : null,
                        child: FaIcon(
                          FontAwesomeIcons.sliders,
                          size: 12,
                          color: _selectedGroupIds.isNotEmpty
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPageHeader(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }

  /// [kiosk]: true only when rendered inside [_buildKioskScaffold] — hides
  /// the avatar (there's no Profile tab to jump to in kiosk mode) and the
  /// "Enable Kiosk Mode" button (already active, showing it again would
  /// be redundant with the Exit button pinned over the whole screen).
  Widget _buildHeader({bool kiosk = false}) {
    final profile = _userProfile ?? widget.authService?.currentUser;
    final l10n = AppLocalizations.of(context)!;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset(
            'assets/icons/Municipal_LOGO.png',
            width: 40,
            height: 40,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Both lines shrink to fit rather than wrap, so the live
              // clock beside the avatar still fits on a narrow phone.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'MUNICIPALITY OF BONGABONG',
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'eBongabong Calendar',
                  maxLines: 1,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (!kiosk && profile?.isKioskAccount == true)
          IconButton(
            key: const Key('enable-kiosk-mode-button'),
            tooltip: l10n.enableKioskModeButton,
            onPressed: () => unawaited(_setKioskModeActive(true)),
            icon: const FaIcon(FontAwesomeIcons.tv, size: 20),
          ),
        // Live Philippine time, whatever the device's own timezone is —
        // also on the kiosk display, where there's no avatar beside it.
        const ManilaClock(),
        if (!kiosk && widget.authService != null) ...[
          const SizedBox(width: 8),
          InkWell(
            onTap: () => _handleTabSelected(_profileTabIndex),
            borderRadius: BorderRadius.circular(28),
            child: RoleAvatarFrame(
              role: profile?.role ?? 'citizen',
              size: 48,
              child: profile?.avatarUrl != null
                  ? avatarImage(profile!.avatarUrl!)
                  : IconBadge(
                      icon: FontAwesomeIcons.circleUser,
                      tint: Theme.of(context).colorScheme.primary,
                      size: 48,
                      iconSize: 20,
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildUpcomingHeader() {
    final l10n = AppLocalizations.of(context)!;
    final selected = _selectedDay;
    final isToday = selected == null || isSameDay(selected, DateTime.now());
    return Row(
      children: [
        // Flexible: "Events for Saturday, November 14, 2026" is wider than a
        // phone, so it wraps instead of overflowing.
        Flexible(
          child: Text(
            isToday ? l10n.upcomingHeader : l10n.eventsForDate(_formatDate(selected)),
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  /// Nearest events strictly after now, filtered the same way
  /// [_getEventsForDay] is, for the "nothing today" fallback below.
  List<BarangayEvent> _nearestUpcomingEvents({int limit = 5}) {
    final now = DateTime.now();
    final events = _events
        .where(_passesTypeFilter)
        .where(_passesCalendarSearch)
        .where((event) => event.startTime.isAfter(now))
        .toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    return events.take(limit).toList();
  }

  List<Widget> _buildUpcomingEventCards() {
    if (!_eventsLoaded) return [_buildLoadingPanel()];
    final l10n = AppLocalizations.of(context)!;

    final events = _getEventsForDay(_selectedDay ?? _focusedDay);

    if (events.isEmpty) {
      // Only today's own (empty) view gets the "here's what's coming up"
      // fallback — a specific day the user deliberately picked just shows
      // it's empty, rather than substituting unrelated events.
      final selected = _selectedDay;
      final isToday = selected == null || isSameDay(selected, DateTime.now());
      final fallback = isToday ? _nearestUpcomingEvents() : const <BarangayEvent>[];

      if (fallback.isEmpty) {
        return [
          GlassPanel(
            child: Text(
              l10n.noEventsForDate(_formatDate(_selectedDay ?? _focusedDay)),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ];
      }

      return [
        GlassPanel(
          child: Text(
            l10n.nothingTodayFallback,
            style:
                TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 12),
        for (final event in fallback) ...[
          _buildEventCard(event),
          const SizedBox(height: 12),
        ],
      ];
    }

    return [
      for (final event in events) ...[
        _buildEventCard(event),
        const SizedBox(height: 12),
      ],
    ];
  }

  List<BarangayEvent> _filteredFeedEvents() {
    final query = _feedSearchQuery.trim().toLowerCase();
    final events = _events.where((event) {
      if (!_matchesTypeFilter(_feedTypeFilters, event)) return false;
      if (query.isEmpty) return true;
      final haystack = [
        event.title,
        event.location,
        event.description,
        event.creatorLabel ?? '',
        event.groupName ?? '',
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
    return _oneCardPerSeries(events)..sort(_compareFeedEvents);
  }

  int _compareFeedEvents(BarangayEvent a, BarangayEvent b) {
    switch (_feedSort) {
      case _FeedSort.newest:
        return b.createdAt.compareTo(a.createdAt);
      case _FeedSort.oldest:
        return a.createdAt.compareTo(b.createdAt);
      case _FeedSort.upcoming:
        // Events that haven't ended, soonest first; then past events,
        // most recent first.
        final now = DateTime.now();
        final aDone = a.endTime.isBefore(now);
        final bDone = b.endTime.isBefore(now);
        if (aDone != bDone) return aDone ? 1 : -1;
        return aDone
            ? b.startTime.compareTo(a.startTime)
            : a.startTime.compareTo(b.startTime);
      case _FeedSort.title:
        final byTitle =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        return byTitle != 0 ? byTitle : a.startTime.compareTo(b.startTime);
    }
  }

  void _setFeedSort(_FeedSort sort) {
    if (sort == _feedSort) return;
    setState(() {
      _feedSort = sort;
      _feedPage = 0;
    });
    unawaited(SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_feedSortKey, sort.name)));
  }

  String _feedSortLabel(AppLocalizations l10n, _FeedSort sort) => switch (sort) {
        _FeedSort.newest => l10n.feedSortNewest,
        _FeedSort.oldest => l10n.feedSortOldest,
        _FeedSort.upcoming => l10n.feedSortUpcoming,
        _FeedSort.title => l10n.feedSortTitle,
      };

  /// The Feed's sort menu, beside the search field. Tinted while a sort
  /// other than the default (newest posted) is on.
  Widget _buildFeedSortButton() {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final active = _feedSort != _FeedSort.newest;
    final color = active ? colorScheme.primary : colorScheme.onSurfaceVariant;
    return PopupMenuButton<_FeedSort>(
      key: const Key('feed-sort-button'),
      tooltip: '${l10n.feedSortTooltip}: ${_feedSortLabel(l10n, _feedSort)}',
      initialValue: _feedSort,
      onSelected: _setFeedSort,
      itemBuilder: (context) => [
        for (final sort in _FeedSort.values)
          PopupMenuItem(
            key: Key('feed-sort-${sort.name}'),
            value: sort,
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: sort == _feedSort
                      ? FaIcon(FontAwesomeIcons.check,
                          size: 14, color: colorScheme.primary)
                      : null,
                ),
                Flexible(child: Text(_feedSortLabel(l10n, sort))),
              ],
            ),
          ),
      ],
      child: GlassPanel(
        borderRadius: 16,
        tint: active ? colorScheme.primary : null,
        padding: const EdgeInsets.all(18),
        child: FaIcon(FontAwesomeIcons.arrowDownWideShort, size: 18, color: color),
      ),
    );
  }

  /// Every date of [event]'s series, earliest first — just [event] for an
  /// ordinary event. (A series' dates share their visibility, so they're
  /// all in [_events].)
  List<BarangayEvent> _seriesDates(BarangayEvent event) {
    if (!event.isInSeries) return [event];
    final dates = _events.where((e) => e.homeId == event.homeId).toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    return dates.isEmpty ? [event] : dates;
  }

  /// An event on several dates is one post in the Feed (and one "new
  /// event" notice), not one per date: shown by its next date that hasn't
  /// ended, or its latest date once they all have. Keeps [events]' order.
  List<BarangayEvent> _oneCardPerSeries(List<BarangayEvent> events) {
    final now = DateTime.now();
    final shown = <String, BarangayEvent>{};
    for (final event in events) {
      final current = shown[event.homeId];
      if (current == null) {
        shown[event.homeId] = event;
        continue;
      }
      final currentUpcoming = !current.endTime.isBefore(now);
      final eventUpcoming = !event.endTime.isBefore(now);
      final better = currentUpcoming != eventUpcoming
          ? eventUpcoming
          : eventUpcoming
              ? event.startTime.isBefore(current.startTime)
              : event.startTime.isAfter(current.startTime);
      if (better) shown[event.homeId] = event;
    }
    return shown.values.toList();
  }

  /// Day-group header for the feed's timeline, based on when the event was
  /// *posted* (`createdAt`) — the feed stays sorted newest-posted-first,
  /// like a social feed, just with clearer day breaks.
  String _feedDayLabel(DateTime time) {
    final l10n = AppLocalizations.of(context)!;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(time.year, time.month, time.day);
    final diff = today.difference(date).inDays;
    if (diff == 0) return l10n.eventChatToday;
    if (diff == 1) return l10n.eventChatYesterday;
    if (diff == -1) return l10n.feedTomorrow;
    return DateFormat(time.year == now.year ? 'EEEE, MMM d' : 'EEEE, MMM d, y')
        .format(time);
  }

  /// The day header an entry falls under for the current sort: the day it
  /// was posted, or (sorted by event date) the day it happens. Null when
  /// sorted by title — that order has no day breaks.
  String? _feedGroupLabel(BarangayEvent event) => switch (_feedSort) {
        _FeedSort.newest || _FeedSort.oldest => _feedDayLabel(event.createdAt),
        _FeedSort.upcoming => _feedDayLabel(event.startTime),
        _FeedSort.title => null,
      };

  Widget _buildFeedTab() {
    final l10n = AppLocalizations.of(context)!;
    final feedEvents = _filteredFeedEvents();
    final hasActiveFilter =
        _feedTypeFilters.isNotEmpty || _feedSearchQuery.trim().isNotEmpty;
    final colorScheme = Theme.of(context).colorScheme;

    final totalPages =
        feedEvents.isEmpty ? 1 : (feedEvents.length / _feedPageSize).ceil();
    final safePage = _feedPage.clamp(0, totalPages - 1);
    final pageStart = safePage * _feedPageSize;
    final pageEnd = (pageStart + _feedPageSize) > feedEvents.length
        ? feedEvents.length
        : pageStart + _feedPageSize;
    final pageEvents = feedEvents.sublist(pageStart, pageEnd);

    return RefreshIndicator(
      onRefresh: _refreshEvents,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 130),
        children: [
          Row(
            children: [
              Expanded(child: _buildPageHeader(l10n.feedTitle, l10n.feedSubtitle)),
              if (_canOpenChats) ...[
                const SizedBox(width: 12),
                _buildChatsButton(),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _feedSearchController,
                  onChanged: (value) => setState(() {
                    _feedSearchQuery = value;
                    _feedPage = 0;
                  }),
                  decoration: InputDecoration(
                    labelText: l10n.feedSearchLabel,
                    hintText: l10n.feedSearchHint,
                    prefixIcon:
                        glassFieldIcon(FontAwesomeIcons.magnifyingGlass, size: 14),
                    prefixIconConstraints: glassFieldIconConstraints,
                    suffixIcon: _feedSearchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.clearSearch,
                            icon: const FaIcon(FontAwesomeIcons.xmark, size: 14),
                            onPressed: () {
                              _feedSearchController.clear();
                              setState(() {
                                _feedSearchQuery = '';
                                _feedPage = 0;
                              });
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _buildFeedSortButton(),
            ],
          ),
          const SizedBox(height: 12),
          _buildTypeFilterChips(_feedTypeFilters, keyPrefix: 'feed'),
          const SizedBox(height: 18),
          if (!_eventsLoaded)
            _buildLoadingPanel()
          else if (feedEvents.isEmpty)
            GlassPanel(
              child: Text(
                hasActiveFilter ? l10n.feedEmptyFiltered : l10n.feedEmpty,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            )
          else ...[
            ..._buildFeedTimeline(pageEvents),
            if (totalPages > 1) ...[
              const SizedBox(height: 8),
              _buildFeedPaginationBar(safePage, totalPages),
            ],
          ],
        ],
      ),
    );
  }

  /// The Feed tab's Chats button (top right, like Messenger's on a news
  /// feed): opens [ChatsPage], with a badge counting chats that have
  /// something unread.
  Widget _buildChatsButton() {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _chatActivity!,
      builder: (context, _) {
        final unread = _unreadChatCount;
        return Tooltip(
          message: unread > 0 ? l10n.chatsButtonUnreadTooltip(unread) : l10n.chatsButtonTooltip,
          child: Badge(
            key: const Key('feed-chats-badge'),
            isLabelVisible: unread > 0,
            label: Text(unread > 99 ? '99+' : '$unread'),
            offset: const Offset(-4, -4),
            child: InkWell(
              key: const Key('feed-chats-button'),
              borderRadius: BorderRadius.circular(16),
              onTap: _openChatsPage,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colorScheme.primary.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FaIcon(FontAwesomeIcons.solidComments, size: 16, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      l10n.chatsButton,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colorScheme.primary,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openChatsPage() async {
    final activity = _chatActivity;
    final userId = _currentUserId;
    if (activity == null || userId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatsPage(
          repository: widget.eventRepository,
          activity: activity,
          currentUserId: userId,
          events: () => _events,
          onOpenChat: _openEventChat,
          eventBadge: (event) => IconBadge(
            icon: _getEventIcon(event.title),
            tint: colorForKey(event.colorKey) ?? _getEventTint(event.title),
          ),
        ),
      ),
    );
  }

  Widget _buildFeedPaginationBar(int currentPage, int totalPages) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return GlassPanel(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('feed-prev-page'),
            tooltip: l10n.previousPage,
            onPressed: currentPage > 0
                ? () => setState(() => _feedPage = currentPage - 1)
                : null,
            icon: FaIcon(
              FontAwesomeIcons.chevronLeft,
              size: 15,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: Text(
              l10n.pageOfTotal(currentPage + 1, totalPages),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
          IconButton(
            key: const Key('feed-next-page'),
            tooltip: l10n.nextPage,
            onPressed: currentPage < totalPages - 1
                ? () => setState(() => _feedPage = currentPage + 1)
                : null,
            icon: FaIcon(
              FontAwesomeIcons.chevronRight,
              size: 15,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the feed's day-grouped timeline: a header per day break, and a
  /// vertical rail + dot down the left of each entry connecting it to its
  /// neighbors within the same day group (gapped at the very top/bottom of
  /// each group, like a typical social-feed/agenda timeline).
  List<Widget> _buildFeedTimeline(List<BarangayEvent> events) {
    final widgets = <Widget>[];
    String? currentLabel;

    for (var i = 0; i < events.length; i++) {
      final event = events[i];
      final label = _feedGroupLabel(event);
      if (label != null && label != currentLabel) {
        currentLabel = label;
        widgets.add(Padding(
          padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 20, bottom: 10),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ));
      }
      final isFirstInGroup =
          i == 0 || _feedGroupLabel(events[i - 1]) != label;
      final isLastInGroup = i == events.length - 1 ||
          _feedGroupLabel(events[i + 1]) != label;
      widgets.add(_buildTimelineEntry(event,
          isFirst: isFirstInGroup, isLast: isLastInGroup));
    }
    return widgets;
  }

  Widget _buildTimelineEntry(BarangayEvent event,
      {required bool isFirst, required bool isLast}) {
    final tint = colorForKey(event.colorKey) ?? _getEventTint(event.title);
    final railColor = tint.withValues(alpha: 0.3);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Column(
              children: [
                Text(
                  event.isAllDay ? AppLocalizations.of(context)!.allDayButton : _formatTime(event.startTime),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 2,
                  height: 6,
                  color: isFirst ? Colors.transparent : railColor,
                ),
                Container(
                  width: 10,
                  height: 10,
                  decoration:
                      BoxDecoration(shape: BoxShape.circle, color: tint),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: isLast ? Colors.transparent : railColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _buildFeedCard(event),
            ),
          ),
        ],
      ),
    );
  }

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(time);
  }

  Widget _buildFeedCard(BarangayEvent event) {
    final colorScheme = Theme.of(context).colorScheme;
    final isNew = event.createdAt.millisecondsSinceEpoch > _feedNewThreshold;
    final postedBy = event.creatorLabel ?? 'eBongabong Calendar';

    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: () => _showEventDetails(event),
      child: GlassPanel(
        borderRadius: 26,
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(
                icon: _getEventIcon(event.title),
                tint: colorForKey(event.colorKey) ?? _getEventTint(event.title)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    // A Row here can hard-overflow on narrow phones — the
                    // type pill's icon alone doesn't compress, so once the
                    // title's flex share leaves it too little room there's
                    // no amount of text-shrinking that helps. Wrap instead
                    // drops the pill (and NEW badge) to their own line when
                    // there's no room, and behaves identically to Row
                    // (single line) whenever everything already fits.
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        event.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (isNew)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFFE53935).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFFE53935)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: const Text(
                            'NEW',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFE53935),
                            ),
                          ),
                        ),
                      _buildEventTypePill(event),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FaIcon(
                        event.isMultiDay
                            ? FontAwesomeIcons.calendarWeek
                            : FontAwesomeIcons.clock,
                        size: 12,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${_dateRangeLabel(event)} • ${_timeRangeLabel(event)}',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: colorScheme.onSurface,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  // One card stands for every date of an event on several
                  // dates (see _oneCardPerSeries).
                  if (_seriesDates(event).length > 1) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        FaIcon(FontAwesomeIcons.repeat, size: 12, color: colorScheme.primary),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)!.feedMoreDates(_seriesDates(event).length - 1),
                            key: Key('feed-more-dates-${event.homeId}'),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.primary,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FaIcon(
                        FontAwesomeIcons.locationDot,
                        size: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          event.location,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _PosterAvatar(event: event, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Posted by $postedBy • ${_relativeTime(event.createdAt)}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _buildChatIndicator(event),
                const SizedBox(height: 8),
                FaIcon(
                  FontAwesomeIcons.chevronRight,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateBanner(AppUpdateInfo update) {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.circleInfo,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Version ${update.latestVersion} is available',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    // Under the version (not another button in the row),
                    // so the banner still fits a narrow phone.
                    if (update.whatsNew.isNotEmpty)
                      TextButton(
                        key: const Key('update-banner-whats-new'),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => unawaited(showWhatsNewSheet(context, update.latestVersion, update.whatsNew)),
                        child: Text(AppLocalizations.of(context)!.whatsNewSeeButton),
                      ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => unawaited(_openUpdate(update)),
                child: const Text('Update'),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: () => setState(() => _availableUpdate = null),
                icon: const FaIcon(FontAwesomeIcons.xmark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Shown while the server can't be reached: the events on screen are the
  /// copy saved on this device (see lib/offline_cache.dart), as of when.
  /// [roomOnRight] keeps the text clear of the kiosk/guest exit button that
  /// floats over the top-right corner.
  Widget _buildOfflineBar({bool roomOnRight = false}) {
    return ValueListenableBuilder<EventSyncStatus>(
      valueListenable: widget.eventRepository.syncStatus,
      builder: (context, status, _) {
        if (!status.offline) return const SizedBox.shrink();
        final l10n = AppLocalizations.of(context)!;
        final colorScheme = Theme.of(context).colorScheme;
        final savedAt = status.savedAt;
        final detail = savedAt == null
            ? l10n.offlineNoSavedEvents
            : l10n.offlineLastUpdated(DateFormat('MMM d, h:mm a').format(savedAt));
        return Material(
          key: const Key('offline-bar'),
          color: colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 6, roomOnRight ? 68 : 8, 6),
            child: Row(
              children: [
                FaIcon(FontAwesomeIcons.plugCircleXmark, size: 16, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.offlineTitle,
                        style: TextStyle(color: colorScheme.onSurface, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        detail,
                        key: const Key('offline-bar-detail'),
                        style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('offline-bar-retry'),
                  onPressed: _resubscribeEvents,
                  child: Text(l10n.offlineRetryButton),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNewEventNoticeSlot() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) => ClipRect(
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, -0.25), end: Offset.zero)
              .animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
      child: _activeNewEventNotice == null
          ? const SizedBox.shrink(key: ValueKey('no-new-event-notice'))
          : KeyedSubtree(
              key: ValueKey(_activeNewEventNotice),
              child: _buildNewEventBanner(_activeNewEventNotice!),
            ),
    );
  }

  Widget _buildNewEventBanner(_NewEventNotice notice) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final event = notice.event;
    final isReminder = notice.kind == _NoticeKind.reminder;
    final chat = notice.kind == _NoticeKind.chat ? notice.chat : null;
    final tint = chat != null
        ? colorScheme.primary
        : isReminder
            ? const Color(0xFFFFA726)
            : event != null
                ? (colorForKey(event.colorKey) ?? _getEventTint(event.title))
                : colorScheme.primary;
    final icon = chat != null
        ? FontAwesomeIcons.solidComment
        : isReminder
            ? FontAwesomeIcons.bell
            : event != null
                ? _getEventIcon(event.title)
                : FontAwesomeIcons.calendarDays;
    final String label;
    final String title;
    if (chat != null) {
      // "New message · Mayor Staff Meeting" over "Juan: See you there!"
      label = event != null ? l10n.eventChatNoticeLabel(event.title) : l10n.eventChatNoticeGenericLabel;
      final author = chat.authorName?.trim();
      final preview = chat.preview?.trim() ?? '';
      title = author != null && author.isNotEmpty ? '$author: $preview' : preview;
    } else {
      label = isReminder ? l10n.eventReminderNoticeLabel : 'New event posted';
      title = event != null
          ? event.title
          : isReminder
              ? l10n.eventReminderGenericTitle
              : '${notice.count} new events posted';
    }

    return Material(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: InkWell(
            key: Key('new-event-notice-${notice.kind.name}'),
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              _dismissNewEventNotice();
              if (chat != null) {
                unawaited(_openChatById(chat.eventId));
              } else if (event != null) {
                unawaited(_showEventDetails(event));
              } else if (!isReminder) {
                _handleTabSelected(1);
              }
            },
            child: GlassPanel(
              borderRadius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  IconBadge(icon: icon, tint: tint, size: 40, iconSize: 16),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                              ),
                        ),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    onPressed: _dismissNewEventNotice,
                    icon: const FaIcon(FontAwesomeIcons.xmark, size: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Google-Calendar-style cells (CalendarCellStyle.titles): day number on
  // top, then one colored chip per event. Sizes are in logical pixels.
  static const double _titleDayNumberHeight = 24;
  static const double _titleChipHeight = 15;
  static const double _titleChipGap = 2;
  static const double _titleMoreLineHeight = 12;
  static const int _titleMonthSlots = 3;
  static const int _titleWeekSlots = 7;
  static const double _titleMonthRowHeight = _titleDayNumberHeight +
      _titleMonthSlots * (_titleChipHeight + _titleChipGap) +
      _titleMoreLineHeight +
      5;
  static const double _titleWeekRowHeight = _titleDayNumberHeight +
      _titleWeekSlots * (_titleChipHeight + _titleChipGap) +
      _titleMoreLineHeight +
      5;

  /// The Sunday that starts [day]'s row (TableCalendar's default
  /// startingDayOfWeek), as a UTC day key like [BarangayEvent.dayKey].
  DateTime _rowStartFor(DateTime day) => DateTime.utc(day.year, day.month, day.day - (day.weekday % 7));

  /// The days of [day]'s row that are actually drawn. Month view hides
  /// other months' days, so a row there is clipped to [day]'s own month;
  /// Week view always shows all seven.
  ({DateTime start, DateTime end}) _visibleRowRange(DateTime day, {required bool isWeek}) {
    final rowStart = _rowStartFor(day);
    final rowEnd = rowStart.add(const Duration(days: 6));
    if (isWeek) return (start: rowStart, end: rowEnd);
    final monthStart = DateTime.utc(day.year, day.month, 1);
    final monthEnd = DateTime.utc(day.year, day.month + 1, 0);
    return (
      start: rowStart.isBefore(monthStart) ? monthStart : rowStart,
      end: rowEnd.isAfter(monthEnd) ? monthEnd : rowEnd,
    );
  }

  /// Which vertical lane each date-range event gets within one visible
  /// row, so its bar sits at the same height on every day it spans (the
  /// way Google Calendar lines them up). Earlier-starting, then longer,
  /// events get the upper lanes; a lane is reused once it's free again.
  Map<String, int> _multiDayLanes(({DateTime start, DateTime end}) range) {
    final byId = <String, BarangayEvent>{};
    for (var day = range.start; !day.isAfter(range.end); day = day.add(const Duration(days: 1))) {
      for (final event in _getEventsForDay(day)) {
        if (event.isMultiDay) byId[event.id] = event;
      }
    }
    final events = byId.values.toList()
      ..sort((a, b) {
        final byStart = a.dayKey.compareTo(b.dayKey);
        if (byStart != 0) return byStart;
        final byEnd = b.endDayKey.compareTo(a.endDayKey);
        if (byEnd != 0) return byEnd;
        return a.id.compareTo(b.id);
      });

    final laneEnds = <DateTime>[];
    final lanes = <String, int>{};
    for (final event in events) {
      final segment = _segmentInRange(event, range);
      var lane = laneEnds.indexWhere((end) => end.isBefore(segment.start));
      if (lane == -1) {
        lane = laneEnds.length;
        laneEnds.add(segment.end);
      } else {
        laneEnds[lane] = segment.end;
      }
      lanes[event.id] = lane;
    }
    return lanes;
  }

  /// The part of [event]'s date range that falls inside [range].
  ({DateTime start, DateTime end}) _segmentInRange(BarangayEvent event, ({DateTime start, DateTime end}) range) => (
        start: event.dayKey.isBefore(range.start) ? range.start : event.dayKey,
        end: event.endDayKey.isAfter(range.end) ? range.end : event.endDayKey,
      );

  Widget _buildTitleDayNumber(DateTime day, {bool isSelected = false, bool isOutside = false}) {
    final colorScheme = Theme.of(context).colorScheme;
    final isToday = isSameDay(day, DateTime.now());
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        margin: const EdgeInsets.only(top: 2),
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: isToday
            ? BoxDecoration(color: colorScheme.primary, shape: BoxShape.circle)
            : isSelected
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: colorScheme.primary, width: 1.4),
                  )
                : null,
        child: Text(
          '${day.day}',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isToday || isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isToday
                ? colorScheme.onPrimary
                : isOutside
                    ? colorScheme.onSurfaceVariant.withValues(alpha: 0.6)
                    : colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  /// One event chip. A date-range event is drawn once per row, on its
  /// first visible day, as a single bar [spanDays] cells wide that
  /// overflows over the following cells (which leave that lane empty) —
  /// so the title reads across the whole bar instead of being cut off at
  /// every day boundary.
  Widget _buildTitleChip(
    BarangayEvent event,
    DateTime day, {
    required double cellWidth,
    int spanDays = 1,
    bool continuesBefore = false,
    bool continuesAfter = false,
  }) {
    final tint = _tintForEvent(event);
    final onTint = tint.computeLuminance() > 0.5 ? Colors.black87 : Colors.white;
    final leftGap = continuesBefore ? 0.0 : 2.0;
    final rightGap = continuesAfter ? 0.0 : 2.0;
    final width = cellWidth * spanDays - leftGap - rightGap;

    final chip = Container(
      key: Key('calendar-chip-${event.id}-${day.year}-${day.month}-${day.day}'),
      width: width,
      height: _titleChipHeight,
      margin: EdgeInsets.only(left: leftGap),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.horizontal(
          left: Radius.circular(continuesBefore ? 0 : 4),
          right: Radius.circular(continuesAfter ? 0 : 4),
        ),
      ),
      child: Text(
        event.title,
        maxLines: 1,
        softWrap: false,
        overflow: spanDays > 1 ? TextOverflow.ellipsis : TextOverflow.clip,
        style: TextStyle(fontSize: 9.5, height: 1.1, fontWeight: FontWeight.w700, color: onTint),
      ),
    );

    return SizedBox(
      height: _titleChipHeight + _titleChipGap,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: 0,
        maxWidth: width + leftGap,
        child: chip,
      ),
    );
  }

  CalendarBuilders _titleCalendarBuilders({
    required bool isWeek,
    required Map<DateTime, Map<String, int>> laneCache,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final maxSlots = isWeek ? _titleWeekSlots : _titleMonthSlots;

    return CalendarBuilders(
      defaultBuilder: (context, day, focusedDay) => _buildTitleDayNumber(day),
      todayBuilder: (context, day, focusedDay) => _buildTitleDayNumber(day),
      selectedBuilder: (context, day, focusedDay) => _buildTitleDayNumber(day, isSelected: true),
      outsideBuilder: (context, day, focusedDay) => _buildTitleDayNumber(day, isOutside: true),
      markerBuilder: (context, date, _) {
        final dayEvents = _getEventsForDay(date);
        if (dayEvents.isEmpty) return null;

        final day = DateTime.utc(date.year, date.month, date.day);
        final range = _visibleRowRange(day, isWeek: isWeek);
        final lanes = laneCache.putIfAbsent(range.start, () => _multiDayLanes(range));

        // Date-range events take their row-wide lane; single-day events
        // fill whatever slots are left, in start-time order.
        final slots = List<BarangayEvent?>.filled(maxSlots, null);
        var hiddenCount = 0;
        for (final event in dayEvents.where((event) => event.isMultiDay)) {
          final lane = lanes[event.id];
          if (lane != null && lane < maxSlots) {
            slots[lane] = event;
          } else {
            hiddenCount++;
          }
        }
        for (final event in dayEvents.where((event) => !event.isMultiDay)) {
          final free = slots.indexOf(null);
          if (free == -1) {
            hiddenCount++;
          } else {
            slots[free] = event;
          }
        }
        final lastUsed = slots.lastIndexWhere((event) => event != null);

        return Positioned(
          top: _titleDayNumberHeight,
          left: 0,
          right: 0,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cellWidth = constraints.maxWidth;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i <= lastUsed; i++)
                    if (slots[i] == null)
                      const SizedBox(height: _titleChipHeight + _titleChipGap)
                    else if (!slots[i]!.isMultiDay)
                      _buildTitleChip(slots[i]!, day, cellWidth: cellWidth)
                    else
                      Builder(builder: (context) {
                        final event = slots[i]!;
                        final segment = _segmentInRange(event, range);
                        // Later days of the bar: keep the lane, draw nothing
                        // (the bar from the segment's first day covers it).
                        if (!isSameDay(segment.start, day)) {
                          return const SizedBox(height: _titleChipHeight + _titleChipGap);
                        }
                        return _buildTitleChip(
                          event,
                          day,
                          cellWidth: cellWidth,
                          spanDays: segment.end.difference(segment.start).inDays + 1,
                          continuesBefore: event.dayKey.isBefore(segment.start),
                          continuesAfter: event.endDayKey.isAfter(segment.end),
                        );
                      }),
                  if (hiddenCount > 0)
                    Padding(
                      key: Key('calendar-more-${day.year}-${day.month}-${day.day}'),
                      padding: const EdgeInsets.only(left: 3),
                      child: Text(
                        '+$hiddenCount',
                        style: TextStyle(
                          fontSize: 9,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  /// The original Month/Week look: colored dots (single-day events) and
  /// bars (date-range events) under each day number.
  CalendarBuilders _dotCalendarBuilders() {
    final colorScheme = Theme.of(context).colorScheme;
    return CalendarBuilders(
      // Show event markers below dates
      markerBuilder: (context, date, events) {
        final dayEvents = _getEventsForDay(date);
        if (dayEvents.isEmpty) return null;

        // Each marker takes its event's own color label (or the
        // same fallback tint its card uses), so a glance at the
        // grid shows *which* events are on a day, not just that
        // something is. Single-day events are dots; multi-day
        // events (e.g. a 3-day fiesta) are a bar repeated on every
        // day they span. Capped so a busy day still fits the cell.
        const maxDots = 3;
        const maxBars = 2;
        final singleDay = dayEvents.where((event) => !event.isMultiDay).toList();
        final multiDay = dayEvents.where((event) => event.isMultiDay).toList();
        final dots = singleDay.take(maxDots).toList();
        final bars = multiDay.take(maxBars).toList();
        final hiddenCount = (singleDay.length - dots.length) + (multiDay.length - bars.length);

        return Positioned(
          bottom: 1,
          child: Column(
            key: Key('calendar-markers-${date.year}-${date.month}-${date.day}'),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dots.isNotEmpty || hiddenCount > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final event in dots)
                      Container(
                        key: Key('calendar-dot-${event.id}'),
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: _tintForEvent(event),
                          shape: BoxShape.circle,
                        ),
                      ),
                    if (hiddenCount > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 1),
                        child: Text(
                          '+',
                          style: TextStyle(
                            fontSize: 8,
                            height: 0.8,
                            fontWeight: FontWeight.w800,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              for (final event in bars)
                Container(
                  key: Key('calendar-bar-${event.id}'),
                  width: 18,
                  height: 3,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: _tintForEvent(event),
                    borderRadius: const BorderRadius.all(Radius.circular(2)),
                  ),
                ),
            ],
          ),
        );
      },

      // Highlight today
      todayBuilder: (context, day, focusedDay) {
        return Container(
          margin: const EdgeInsets.all(4.0),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colorScheme.primary,
            shape: BoxShape.circle,
          ),
          child: Text(
            day.day.toString(),
            style: TextStyle(
              color: colorScheme.onPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      },

      // Customize selected day
      selectedBuilder: (context, day, focusedDay) {
        return Container(
          margin: const EdgeInsets.all(4.0),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: 0.16),
            shape: BoxShape.circle,
            border: Border.all(color: colorScheme.primary, width: 1.6),
          ),
          child: Text(
            day.day.toString(),
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      },
    );
  }

  Widget _buildCalendar() {
    final colorScheme = Theme.of(context).colorScheme;
    final showTitles = widget.themeController.calendarCellStyle == CalendarCellStyle.titles;
    final isWeek = _calendarFormat == CalendarFormat.week;
    // Fresh per build, so lanes always reflect the current events/filters.
    final laneCache = <DateTime, Map<String, int>>{};

    return GlassPanel(
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: Column(
        children: [
          TableCalendar(
            firstDay: DateTime.utc(2020, 1, 1),
            lastDay: DateTime.utc(2030, 12, 31),
            focusedDay: _focusedDay,
            calendarFormat: _calendarFormat,
            // Titles need taller cells: a day number plus a few event chips.
            rowHeight: showTitles ? (isWeek ? _titleWeekRowHeight : _titleMonthRowHeight) : 52,
            // Horizontal swipe still pages between months/weeks; the
            // vertical swipe that silently flips Month<->Week format is
            // disabled — that's the Month/Week/List buttons' job now, not
            // a gesture the user might trigger by accident.
            availableGestures: AvailableGestures.horizontalSwipe,
            availableCalendarFormats: const {
              CalendarFormat.month: 'Monthly',
              CalendarFormat.week: 'Weekly',
            },
            selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
            onDaySelected: (selectedDay, focusedDay) {
              unawaited(_openDayDetail(selectedDay));
            },
            onFormatChanged: (format) {
              setState(() {
                _viewMode = format == CalendarFormat.week
                    ? _CalendarViewMode.week
                    : _CalendarViewMode.month;
              });
            },
            onPageChanged: (focusedDay) {
              _focusedDay = focusedDay;
            },
            calendarBuilders: showTitles
                ? _titleCalendarBuilders(isWeek: isWeek, laneCache: laneCache)
                : _dotCalendarBuilders(),
            // Styling
            headerStyle: HeaderStyle(
              formatButtonVisible: false,
              titleCentered: true,
              formatButtonShowsNext: false,
              leftChevronIcon: FaIcon(FontAwesomeIcons.chevronLeft,
                  size: 15, color: colorScheme.onSurfaceVariant),
              rightChevronIcon: FaIcon(FontAwesomeIcons.chevronRight,
                  size: 15, color: colorScheme.onSurfaceVariant),
              titleTextStyle: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: colorScheme.onSurface),
              decoration: const BoxDecoration(),
            ),
            daysOfWeekStyle: DaysOfWeekStyle(
              weekdayStyle: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
              weekendStyle: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            calendarStyle: CalendarStyle(
              outsideDaysVisible: false,
              defaultTextStyle: TextStyle(color: colorScheme.onSurface),
              weekendTextStyle: TextStyle(color: colorScheme.onSurface),
              todayDecoration: BoxDecoration(
                color: colorScheme.primary,
                shape: BoxShape.circle,
              ),
              selectedDecoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              markerDecoration: BoxDecoration(
                color: colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Shares an event as plain text via the platform share sheet (Messenger,
  /// SMS, email, etc.) — separate from [_showEventDetails], since every
  /// event that's visible to the viewer should be shareable regardless of
  /// their edit/delete permissions on it.
  Future<void> _shareEvent(BarangayEvent event) async {
    final lines = [
      event.title,
      '${_dateRangeLabel(event)} • ${_timeRangeLabel(event)}',
      event.location,
      if (event.description.isNotEmpty) event.description,
    ];
    await SharePlus.instance.share(
      ShareParams(text: lines.join('\n'), subject: event.title),
    );
  }

  /// Hands the event to Google Calendar's "create event" template, which opens
  /// pre-filled and lets the user confirm before saving. Deliberately a plain
  /// URL rather than an OAuth/API integration — it needs no Google sign-in on
  /// our side, no stored tokens, and works on Android (opens the Google
  /// Calendar app), web, and desktop alike.
  Future<void> _addToGoogleCalendar(BarangayEvent event) async {
    final l10n = AppLocalizations.of(context)!;
    // Google wants UTC "basic" ISO-8601 for both ends, e.g. 20260812T010000Z.
    String stamp(DateTime t) =>
        DateFormat("yyyyMMdd'T'HHmmss'Z'").format(t.toUtc());
    // All-day events are date-only in the event's own local dates, with an
    // exclusive end date (the day after the last day).
    String allDayStamp(DateTime t) => DateFormat('yyyyMMdd').format(t);
    final details = [
      if (event.description.isNotEmpty) event.description,
      if (event.creatorLabel != null)
        '${l10n.detailPostedBy}: ${event.creatorLabel}',
      if (event.contactNumber != null && event.contactNumber!.trim().isNotEmpty)
        '${l10n.detailContact}: ${event.contactNumber}',
    ].join('\n\n');
    // Uri.https percent-encodes the values for us — titles/locations here
    // routinely contain spaces, "&", and Filipino accented characters.
    final uri = Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': event.title,
      'dates': event.isAllDay
          ? '${allDayStamp(event.startTime)}/${allDayStamp(event.endTime.add(const Duration(days: 1)))}'
          : '${stamp(event.startTime)}/${stamp(event.endTime)}',
      if (details.isNotEmpty) 'details': details,
      if (event.location.isNotEmpty) 'location': event.location,
    });
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.googleCalendarError)),
      );
    }
  }

  Future<void> _showEventDetails(BarangayEvent event) async {
    final l10n = AppLocalizations.of(context)!;
    final formattedDate = _dateRangeLabel(event);
    final eventTint = colorForKey(event.colorKey) ?? _getEventTint(event.title);

    // Time/Location/Posted-by/Group, all sharing one tint (the event's own
    // type color) and grouped into a single card with dividers, instead of
    // four separately-tinted, identically-shaped floating containers.
    final seriesDates = _seriesDates(event);
    final infoRows = <Widget>[
      _DetailInfoRow(
        icon: FontAwesomeIcons.clock,
        tint: eventTint,
        label: l10n.detailTime,
        value: _timeRangeLabel(event),
      ),
      // Every date of an event on several dates, this one included.
      if (seriesDates.length > 1)
        _DetailInfoRow(
          key: const Key('event-details-dates'),
          icon: FontAwesomeIcons.repeat,
          tint: eventTint,
          label: l10n.detailDates,
          value: seriesDates.map(_dateRangeLabel).join('\n'),
        ),
      _DetailInfoRow(
        icon: FontAwesomeIcons.locationDot,
        tint: eventTint,
        label: l10n.detailLocation,
        value: event.location,
      ),
      if (event.creatorLabel != null)
        _DetailInfoRow(
          icon: FontAwesomeIcons.userPen,
          leading: _PosterAvatar(event: event, size: 38),
          tint: eventTint,
          label: l10n.detailPostedBy,
          value: event.creatorLabel!,
        ),
      if (event.contactNumber != null && event.contactNumber!.trim().isNotEmpty)
        _DetailInfoRow(
          icon: FontAwesomeIcons.phone,
          tint: eventTint,
          label: l10n.detailContact,
          value: event.contactNumber!,
          trailing: IconButton(
            tooltip: l10n.callButtonTooltip,
            onPressed: () => unawaited(_callNumber(event.contactNumber!)),
            icon: FaIcon(FontAwesomeIcons.phoneVolume, size: 16, color: eventTint),
          ),
        ),
      if (event.eventType == EventType.shared)
        _GroupInfoSection(
          event: event,
          repository: widget.eventRepository,
          tint: eventTint,
        ),
    ];

    // Public and group events each get a chat. Not personal ones (only the
    // creator can see those, so there'd be no one to talk to), and not in
    // a read-only kiosk/guest session, which has no one to post as.
    final chatUserId = _currentUserId;
    final showChat = chatUserId != null && _canChatAbout(event);

    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Stack(
            children: [
              CustomScrollView(
                controller: scrollController,
                slivers: [
                  // Header with close button
                  SliverAppBar(
                    pinned: true,
                    elevation: 0,
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    title: Text(
                      l10n.eventDetailsTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    centerTitle: true,
                    leading: IconButton(
                      icon: const FaIcon(FontAwesomeIcons.xmark),
                      onPressed: () => Navigator.pop(context),
                    ),
                    actions: [
                      // Both hand off to another app, so both stay behind the same
                      // kiosk guard that keeps a shared device inside this app.
                      if (!_kioskModeActive) ...[
                        IconButton(
                          tooltip: l10n.addToGoogleCalendar,
                          icon: const FaIcon(FontAwesomeIcons.calendarPlus, size: 18),
                          onPressed: () => unawaited(_addToGoogleCalendar(event)),
                        ),
                        IconButton(
                          tooltip: l10n.shareEvent,
                          icon: const FaIcon(FontAwesomeIcons.shareNodes, size: 18),
                          onPressed: () => unawaited(_shareEvent(event)),
                        ),
                      ],
                    ],
                  ),
                  // Event details content
                  SliverToBoxAdapter(
                    child: Padding(
                      // Extra bottom room so the chat button never covers the
                      // Edit/Delete buttons once scrolled to the end.
                      padding: EdgeInsets.fromLTRB(20, 20, 20, showChat ? 104 : 40),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Event title with icon — carries the event's own
                          // type color/icon, matching the card that opened this.
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              IconBadge(
                                icon: _getEventIcon(event.title),
                                tint: eventTint,
                                size: 52,
                                iconSize: 22,
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      event.title,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall
                                          ?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      formattedDate,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Time/Location/Posted-by/Group, one card.
                          GlassPanel(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              children: [
                                for (var i = 0; i < infoRows.length; i++) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                    child: infoRows[i],
                                  ),
                                  if (i != infoRows.length - 1)
                                    Divider(
                                      height: 1,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outlineVariant
                                          .withValues(alpha: 0.5),
                                    ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Description section (if not empty) — the one place
                          // that keeps a heavier, bordered treatment, since it's
                          // free-form text rather than a label/value pair.
                          if (event.description.isNotEmpty) ...[
                            Text(
                              l10n.detailDescription,
                              style:
                                  Theme.of(context).textTheme.labelMedium?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                            ),
                            const SizedBox(height: 8),
                            GlassPanel(
                              borderRadius: 12,
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                event.description,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Attachments (loaded on demand — see
                          // _EventAttachmentsSection). Every date of an
                          // event on several dates shares one set of files.
                          _EventAttachmentsSection(
                            eventId: event.homeId,
                            repository: widget.eventRepository,
                            tint: eventTint,
                            iconFor: _getFileIcon,
                          ),

                          // Edit (creator, or an admin of the event's group)
                          // and Delete (creator only) — Edit is the far more
                          // common action, so it gets the primary (filled)
                          // treatment; Delete stays a secondary, error-tinted
                          // outline. Hidden in kiosk mode regardless of
                          // permission — that mode is meant to be read-only
                          // even for an account that could otherwise edit.
                          if (!_kioskModeActive && (_canEditEvent(event) || _canDeleteEvent(event))) ...[
                            Row(
                              children: [
                                if (_canEditEvent(event))
                                  Expanded(
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(vertical: 14),
                                      ),
                                      onPressed: () {
                                        Navigator.pop(context);
                                        unawaited(_openEditEvent(event));
                                      },
                                      icon: const FaIcon(FontAwesomeIcons.penToSquare, size: 16),
                                      label: Text(l10n.edit),
                                    ),
                                  ),
                                if (_canEditEvent(event) && _canDeleteEvent(event))
                                  const SizedBox(width: 10),
                                if (_canDeleteEvent(event))
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            Theme.of(context).colorScheme.error,
                                        side: BorderSide(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error
                                              .withValues(alpha: 0.6),
                                        ),
                                        padding: const EdgeInsets.symmetric(vertical: 14),
                                      ),
                                      onPressed: () {
                                        Navigator.pop(context);
                                        unawaited(_confirmDeleteEvent(event));
                                      },
                                      icon: const FaIcon(FontAwesomeIcons.trashCan,
                                          size: 16),
                                      label: Text(l10n.deleteEventMenuItem),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (showChat)
                Positioned(
                  right: 20,
                  bottom: 20 + MediaQuery.paddingOf(context).bottom,
                  child: EventChatButton(
                    event: event,
                    repository: widget.eventRepository,
                    currentUserId: chatUserId,
                    canModerate: event.createdById == chatUserId || _isStaffAdmin,
                    activity: _chatActivity,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEventCard(BarangayEvent event) {
    final l10n = AppLocalizations.of(context)!;
    final tint = _tintForEvent(event);
    final groupName = event.eventType == EventType.shared ? event.groupName?.trim() : null;

    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: () => _showEventDetails(event),
      child: GlassPanel(
        borderRadius: 26,
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(icon: _getEventIcon(event.title), tint: tint),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          event.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Short "Group" here; the full "Group: «name»" tag is below.
                      _buildEventTypePill(event, showGroupName: false),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FaIcon(
                        FontAwesomeIcons.locationDot,
                        size: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          event.location,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FaIcon(
                        event.isMultiDay
                            ? FontAwesomeIcons.calendarWeek
                            : FontAwesomeIcons.clock,
                        size: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${_dateRangeLabel(event)} • ${_timeRangeLabel(event)}',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  if (event.creatorLabel != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _PosterAvatar(event: event, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.postedByPrefix(event.creatorLabel!),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (groupName != null && groupName.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _buildGroupTag(event, groupName),
                  ],
                  if (event.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      event.description,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (!_kioskModeActive && (_canEditEvent(event) || _canDeleteEvent(event)))
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') {
                        unawaited(_openEditEvent(event));
                      } else if (value == 'delete') {
                        unawaited(_confirmDeleteEvent(event));
                      }
                    },
                    itemBuilder: (context) => [
                      if (_canEditEvent(event))
                        PopupMenuItem(value: 'edit', child: Text(l10n.editEventMenuItem)),
                      if (_canDeleteEvent(event))
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            l10n.deleteEventMenuItem,
                            style:
                                TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                        ),
                    ],
                    icon: FaIcon(
                      FontAwesomeIcons.ellipsisVertical,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  _buildChatIndicator(event),
                ],
              )
            else
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _buildChatIndicator(event),
              ),
          ],
        ),
      ),
    );
  }

  /// The chat pill on an event card (see [EventChatIndicator]) — nothing
  /// for an event without a chat, or before anyone has written in it.
  /// Tapping it goes straight to the chat.
  Widget _buildChatIndicator(BarangayEvent event) {
    final activity = _chatActivity;
    if (activity == null || !_canChatAbout(event)) return const SizedBox.shrink();
    return EventChatIndicator(
      // Shared by every date of an event on several dates.
      eventId: event.homeId,
      activity: activity,
      onTap: () => unawaited(_openEventChat(event)),
    );
  }

  FaIconData _eventTypeIcon(String type) {
    switch (type) {
      case EventType.shared:
        return FontAwesomeIcons.userGroup;
      case EventType.personal:
        return FontAwesomeIcons.lock;
      default:
        return FontAwesomeIcons.globe;
    }
  }

  String _eventTypeLabel(String type) {
    final l10n = AppLocalizations.of(context)!;
    switch (type) {
      case EventType.shared:
        return l10n.eventTypeGroup;
      case EventType.personal:
        return l10n.eventTypePersonal;
      default:
        return l10n.eventTypePublic;
    }
  }

  Color _eventTypeTint(String type) {
    switch (type) {
      case EventType.shared:
        return const Color(0xFF1F9D65);
      case EventType.personal:
        return Theme.of(context).colorScheme.onSurfaceVariant;
      default:
        return const Color(0xFF2B7FFF);
    }
  }

  /// A group event's group color: the one its admins picked, else a steady
  /// color derived from the group id (see [groupColor]).
  Color _groupColorFor(BarangayEvent event) {
    final id = event.groupId ?? '';
    return groupColor(id, _myGroups.where((group) => group.id == id).firstOrNull?.colorKey);
  }

  /// "Group: «name»" tag under a Group event's card details, in that
  /// group's color so groups are easy to tell apart.
  Widget _buildGroupTag(BarangayEvent event, String groupName) {
    final l10n = AppLocalizations.of(context)!;
    final tint = _groupColorFor(event);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FaIcon(FontAwesomeIcons.userGroup, size: 10, color: tint),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${l10n.eventTypeGroup}: $groupName',
              key: Key('event-group-tag-${event.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: tint,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  /// The small type pill on event cards — Public/Personal, "Group: «name»"
  /// in that group's color, or for a calendar event that calendar's own
  /// name, icon, and color.
  Widget _buildEventTypePill(BarangayEvent event, {bool showGroupName = true}) {
    final type = event.eventType;
    final calendar = type == EventType.calendar ? _calendarFor(event) : null;
    final isCalendar = type == EventType.calendar;
    final isGroup = type == EventType.shared;
    final groupName = isGroup && showGroupName ? event.groupName?.trim() ?? '' : '';
    final tint = isCalendar
        ? (colorForKey(calendar?.colorKey) ?? const Color(0xFF8E5BD9))
        : isGroup
            ? _groupColorFor(event)
            : _eventTypeTint(type);
    final icon = isCalendar ? calendarIcon(calendar?.icon ?? 'tag') : _eventTypeIcon(type);
    final label = isCalendar
        ? (calendar?.name ?? event.calendarName ?? 'Calendar')
        : groupName.isNotEmpty
            ? '${_eventTypeLabel(type)}: $groupName'
            : _eventTypeLabel(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FaIcon(icon, size: 9, color: tint),
          const SizedBox(width: 4),
          // A fixed cap (not Flexible/Expanded) — this pill gets placed both
          // inside a bounded Flexible slot and in plain, unbounded Row
          // contexts, and Flexible here would break intrinsic-width
          // computation for the latter. A hard ConstrainedBox works safely
          // in both.
          // The "Group: «name»" pill only sits in the Feed's Wrap (bounded
          // width), so it can shrink with Flexible there.
          if (groupName.isNotEmpty)
            Flexible(child: Text(label, key: Key('event-group-pill-${event.id}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: tint)))
          else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 80),
            child: Text(
              label,
              key: isCalendar ? Key('event-calendar-pill-${event.id}') : null,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: tint,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? get _currentUserId =>
      (_userProfile ?? widget.authService?.currentUser)?.id;

  bool get _canCreateGroups =>
      (_userProfile ?? widget.authService?.currentUser)?.canCreateGroups ??
      false;

  /// Admin or superadmin — e.g. may moderate any event's chat.
  bool get _isStaffAdmin =>
      (_userProfile ?? widget.authService?.currentUser)?.isStaffAdmin ?? false;

  /// The "Manage groups" admin permission (verified badge, ownership
  /// takeover).
  bool get _canManageGroups =>
      (_userProfile ?? widget.authService?.currentUser)?.canManageGroups ?? false;

  /// Citizens don't get a Groups tab at all — group creation/events are an
  /// LGU-level feature (see [[project-event-sharing-model]]), so there's
  /// nothing for them to do there besides being confused by an empty tab.
  bool get _showGroupsTab {
    // No account at all (guest) — nothing loads to "prove otherwise" the
    // way a real user's profile eventually does, so this must be an
    // explicit false rather than the null-role default below, which would
    // otherwise stay wrongly true forever for a guest session.
    if (widget.authService == null) return false;
    return (_userProfile ?? widget.authService?.currentUser)?.role != 'citizen';
  }

  /// Profile's index in the bottom tab bar shifts left by one when the
  /// Groups tab is hidden — Calendar (0) and Feed (1) never move.
  int get _profileTabIndex => _showGroupsTab ? 3 : 2;

  bool _canDeleteEvent(BarangayEvent event) {
    final userId = _currentUserId;
    return userId != null && event.createdById == userId;
  }

  /// Creator can always edit; for a Group event, an admin of that specific
  /// group can too (promoted via the Group Members page) — "in case of
  /// emergency" per the original ask, reusing the existing admin
  /// permission rather than a separate edit-only role.
  bool _canEditEvent(BarangayEvent event) {
    final userId = _currentUserId;
    if (userId == null) return false;
    if (event.createdById == userId) return true;
    if (event.eventType == EventType.calendar) {
      return event.calendarId != null && _myCalendarIds.contains(event.calendarId);
    }
    return event.eventType == EventType.shared &&
        event.groupId != null &&
        _adminGroupIds.contains(event.groupId);
  }

  /// For an event on several dates ([count] of them): act on just
  /// [event]'s date (false) or on every date (true); null if cancelled.
  /// For Delete it's also the confirmation.
  Future<bool?> _askSeriesScope(BarangayEvent event, int count, {required bool delete}) {
    final l10n = AppLocalizations.of(context)!;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(delete ? l10n.seriesDeleteTitle : l10n.seriesEditTitle),
        content: Text(l10n.seriesScopeBody(event.title, count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const Key('series-scope-this-date'),
            style: delete ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error) : null,
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.seriesThisDate),
          ),
          FilledButton(
            key: const Key('series-scope-all-dates'),
            style: delete ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error) : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.seriesAllDates(count)),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteEvent(BarangayEvent event) async {
    final l10n = AppLocalizations.of(context)!;
    final dates = _seriesDates(event);
    if (dates.length > 1) {
      final allDates = await _askSeriesScope(event, dates.length, delete: true);
      if (allDates == null) return;
      if (allDates) {
        // The home date last: deleting it first would hand the shared chat
        // and files to a date about to be deleted too.
        final ordered = [
          ...dates.where((date) => date.id != event.homeId),
          ...dates.where((date) => date.id == event.homeId),
        ];
        for (final date in ordered) {
          await widget.eventRepository.deleteEvent(date.id);
        }
      } else {
        // Its chat and files stay with the other dates.
        await widget.eventRepository.deleteEvent(event.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(allDates
              ? 'Deleted "${event.title}" (all ${dates.length} dates).'
              : 'Deleted "${event.title}" on ${_dateRangeLabel(event)}.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteEventTitle),
        content: Text(l10n.deleteEventConfirm(event.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await widget.eventRepository.deleteEvent(event.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted "${event.title}".')),
    );
  }

  FaIconData _getEventIcon(String title) {
    final lowerTitle = title.toLowerCase();
    if (lowerTitle.contains('meeting') || lowerTitle.contains('assembly')) {
      return FontAwesomeIcons.peopleGroup;
    }
    if (lowerTitle.contains('basketball') ||
        lowerTitle.contains('sport') ||
        lowerTitle.contains('tournament')) {
      return FontAwesomeIcons.basketball;
    }
    if (lowerTitle.contains('vaccin') ||
        lowerTitle.contains('health') ||
        lowerTitle.contains('checkup') ||
        lowerTitle.contains('medical')) {
      return FontAwesomeIcons.syringe;
    }
    if (lowerTitle.contains('garbage') ||
        lowerTitle.contains('waste') ||
        lowerTitle.contains('collection') ||
        lowerTitle.contains('cleanup') ||
        lowerTitle.contains('clean-up')) {
      return FontAwesomeIcons.truckFast;
    }
    if (lowerTitle.contains('fiesta') ||
        lowerTitle.contains('parade') ||
        lowerTitle.contains('festival')) {
      return FontAwesomeIcons.fireFlameCurved;
    }
    return FontAwesomeIcons.calendarDays;
  }

  Color _getEventTint(String title) {
    final lowerTitle = title.toLowerCase();
    if (lowerTitle.contains('meeting') || lowerTitle.contains('assembly')) {
      return const Color(0xFF7C4DFF);
    }
    if (lowerTitle.contains('basketball') ||
        lowerTitle.contains('sport') ||
        lowerTitle.contains('tournament')) {
      return const Color(0xFFFF7043);
    }
    if (lowerTitle.contains('vaccin') ||
        lowerTitle.contains('health') ||
        lowerTitle.contains('checkup') ||
        lowerTitle.contains('medical')) {
      return const Color(0xFF2B7FFF);
    }
    if (lowerTitle.contains('garbage') ||
        lowerTitle.contains('waste') ||
        lowerTitle.contains('collection') ||
        lowerTitle.contains('cleanup') ||
        lowerTitle.contains('clean-up')) {
      return const Color(0xFF1F9D65);
    }
    if (lowerTitle.contains('fiesta') ||
        lowerTitle.contains('parade') ||
        lowerTitle.contains('festival')) {
      return const Color(0xFFFFA726);
    }
    return const Color(0xFF2B7FFF);
  }

  FaIconData _getFileIcon(String mimeType) {
    if (mimeType.contains('image')) return FontAwesomeIcons.image;
    if (mimeType.contains('pdf')) return FontAwesomeIcons.filePdf;
    if (mimeType.contains('video')) return FontAwesomeIcons.video;
    if (mimeType.contains('audio')) return FontAwesomeIcons.fileAudio;
    return FontAwesomeIcons.fileLines;
  }

  String _formatTime(DateTime time) => formatDateTime12Hour(time);

  /// The event's chosen color label, or the keyword-based fallback tint
  /// for older events saved before color labels existed — the same color
  /// its card's icon badge uses.
  Color _tintForEvent(BarangayEvent event) => colorForKey(event.colorKey) ?? _getEventTint(event.title);

  /// "9:00 AM - 10:00 AM", or "All day" for an all-day event.
  String _timeRangeLabel(BarangayEvent event) => event.isAllDay
      ? AppLocalizations.of(context)!.allDayButton
      : '${_formatTime(event.startTime)} - ${_formatTime(event.endTime)}';

  String _formatDate(DateTime date) {
    return DateFormat('EEEE, MMM d, yyyy').format(date);
  }

  /// [_formatDate] for a single-day event, or a compact "MMM d – MMM d,
  /// yyyy" span for a multi-day one.
  String _dateRangeLabel(BarangayEvent event) {
    if (!event.isMultiDay) return _formatDate(event.startTime);
    final sameYear = event.startTime.year == event.endTime.year;
    final start =
        DateFormat(sameYear ? 'MMM d' : 'MMM d, yyyy').format(event.startTime);
    final end = DateFormat('MMM d, yyyy').format(event.endTime);
    return '$start – $end';
  }

}

/// The "Group" block inside the event details sheet for group events:
/// shows which group the event belongs to and how many members it has.
/// A compact icon+label+value row used throughout the event details sheet
/// (Time/Location/Posted-by/Group) — replaces four differently-tinted,
/// identically-shaped `Container`s with one consistent, lighter-weight
/// pattern, all sharing the event's own type color instead of an arbitrary
/// primary/secondary/tertiary rotation.
/// The poster's profile picture, shown next to "By …" / "Posted by" so
/// people can tell at a glance who posted an event. Someone who never set
/// a picture gets the same default profile icon the Profile page shows.
class _PosterAvatar extends StatelessWidget {
  const _PosterAvatar({required this.event, required this.size});

  final BarangayEvent event;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fallback = Container(
      key: const Key('poster-avatar-default'),
      width: size,
      height: size,
      alignment: Alignment.center,
      color: colorScheme.primary.withValues(alpha: 0.16),
      child: FaIcon(FontAwesomeIcons.circleUser, size: size * 0.62, color: colorScheme.primary),
    );
    final avatarUrl = event.createdByAvatarUrl;
    return Container(
      key: Key('poster-avatar-${event.id}'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: ClipOval(
        child: avatarUrl == null || avatarUrl.isEmpty
            ? fallback
            : avatarImage(avatarUrl, width: size, height: size, fallback: fallback),
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({
    super.key,
    required this.icon,
    required this.tint,
    required this.label,
    required this.value,
    this.subtitle,
    this.trailing,
    this.leading,
  });

  final FaIconData icon;

  /// Replaces the icon badge, e.g. the poster's avatar on "Posted by".
  final Widget? leading;
  final Color tint;
  final String label;
  final String value;
  /// Extra line always reserved (even as a placeholder) so async-loaded
  /// content — see [_GroupInfoSection] — never shifts the layout once it
  /// resolves.
  final String? subtitle;

  /// Optional trailing action, e.g. a Call button on the Contact row —
  /// null for every other row.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        leading ?? IconBadge(icon: icon, tint: tint, size: 38, iconSize: 15),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Loads and shows [eventId]'s attached files on demand (not part of the
/// already-fetched event list, since most events have none and fetching
/// eagerly for every card would be wasted work) — tapping one opens a
/// signed download URL the same way the Contact row's Call button
/// launches a `tel:` URL. Stays hidden entirely while empty/loading,
/// same "fail quiet" treatment as [_GroupInfoSection]'s member count.
class _EventAttachmentsSection extends StatefulWidget {
  const _EventAttachmentsSection({
    required this.eventId,
    required this.repository,
    required this.tint,
    required this.iconFor,
  });

  final String eventId;
  final EventRepository repository;
  final Color tint;
  final FaIconData Function(String mimeType) iconFor;

  @override
  State<_EventAttachmentsSection> createState() => _EventAttachmentsSectionState();
}

class _EventAttachmentsSectionState extends State<_EventAttachmentsSection> {
  List<EventAttachment>? _attachments;
  String? _openingId;

  /// Populated eagerly for every image attachment as soon as the list
  /// loads (see [_load]) — so a thumbnail is already on screen by the
  /// time the user looks, and tapping to open the full-screen viewer
  /// needs no further fetch. Never used for non-image attachments, which
  /// still open externally via [EventRepository.getAttachmentDownloadUrl].
  final Map<String, Uint8List> _imageBytes = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final attachments = await widget.repository.listEventAttachments(widget.eventId);
      if (!mounted) return;
      setState(() => _attachments = attachments);
      for (final attachment in attachments) {
        if (attachment.isImage) unawaited(_loadThumbnail(attachment));
      }
    } catch (_) {
      // Section just stays hidden on failure.
    }
  }

  Future<void> _loadThumbnail(EventAttachment attachment) async {
    try {
      final bytes = await widget.repository.downloadEventAttachmentBytes(attachment);
      if (!mounted) return;
      setState(() => _imageBytes[attachment.id] = bytes);
    } catch (_) {
      // Falls back to the generic file icon just for this one attachment.
    }
  }

  /// Opens the swipeable full-screen gallery at [index] of [images],
  /// reusing any thumbnail bytes already downloaded.
  void _openGallery(List<EventAttachment> images, int index) {
    unawaited(Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AttachmentGalleryViewer(
          fileNames: [for (final a in images) a.fileName],
          initialIndex: index,
          initialBytes: {
            for (var i = 0; i < images.length; i++)
              if (_imageBytes[images[i].id] != null) i: _imageBytes[images[i].id]!,
          },
          loadBytes: (i) async {
            final bytes = await widget.repository.downloadEventAttachmentBytes(images[i]);
            _imageBytes[images[i].id] = bytes;
            return bytes;
          },
        ),
      ),
    ));
  }

  /// Non-image: no in-app viewer for arbitrary documents, so this hands
  /// off to whatever the OS/browser opens PDFs/Office files with — via a
  /// short-lived signed URL, not a public one.
  Future<void> _openFile(EventAttachment attachment) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _openingId = attachment.id);
    try {
      final url = await widget.repository.getAttachmentDownloadUrl(attachment);
      final launched = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.attachmentOpenError)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.attachmentOpenError)));
      }
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  /// One collage tile: the photo once its bytes arrive, a soft placeholder
  /// until then, and a dark "+N" scrim when more photos hide behind it.
  Widget _buildPhotoTile(List<EventAttachment> images, int index, int overflow) {
    final colorScheme = Theme.of(context).colorScheme;
    final attachment = images[index];
    final bytes = _imageBytes[attachment.id];
    return Stack(
      fit: StackFit.expand,
      children: [
        if (bytes != null)
          Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
        else
          ColoredBox(
            color: colorScheme.surfaceContainerHighest,
            child: Center(
              child: FaIcon(
                FontAwesomeIcons.image,
                size: 22,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ),
          ),
        if (overflow > 0)
          ColoredBox(
            color: Colors.black54,
            child: Center(
              child: Text(
                '+$overflow',
                style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('event-attachment-${attachment.id}'),
            onTap: () => _openGallery(images, index),
            child: Semantics(label: attachment.fileName, image: true),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final attachments = _attachments;
    if (attachments == null || attachments.isEmpty) return const SizedBox.shrink();
    final images = [for (final a in attachments) if (a.isImage) a];
    final files = [for (final a in attachments) if (!a.isImage) a];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.attachmentsSectionTitle,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 8),
        if (images.isNotEmpty)
          AttachmentCollage(
            count: images.length,
            tileBuilder: (context, i, overflow) => _buildPhotoTile(images, i, overflow),
          ),
        if (images.isNotEmpty && files.isNotEmpty) const SizedBox(height: 8),
        if (files.isNotEmpty)
          GlassPanel(
            borderRadius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              children: [
                for (final attachment in files) ...[
                  InkWell(
                    key: Key('event-attachment-${attachment.id}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: _openingId == null ? () => unawaited(_openFile(attachment)) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      child: Row(
                        children: [
                          IconBadge(
                            icon: widget.iconFor(attachment.mimeType ?? 'application/octet-stream'),
                            tint: widget.tint,
                            size: 34,
                            iconSize: 14,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              attachment.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w500),
                            ),
                          ),
                          if (_openingId == attachment.id)
                            const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            FaIcon(
                              FontAwesomeIcons.arrowUpRightFromSquare,
                              size: 13,
                              color: widget.tint,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (attachment != files.last)
                    Divider(height: 1, color: colorScheme.onSurface.withValues(alpha: 0.08)),
                ],
              ],
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _GroupInfoSection extends StatefulWidget {
  const _GroupInfoSection({
    required this.event,
    required this.repository,
    required this.tint,
  });

  final BarangayEvent event;
  final EventRepository repository;
  final Color tint;

  @override
  State<_GroupInfoSection> createState() => _GroupInfoSectionState();
}

class _GroupInfoSectionState extends State<_GroupInfoSection> {
  int? _memberCount;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCount());
  }

  Future<void> _loadCount() async {
    final groupId = widget.event.groupId;
    if (groupId == null) return;
    try {
      final count = await widget.repository.fetchGroupMemberCount(groupId);
      if (!mounted) return;
      setState(() => _memberCount = count);
    } catch (_) {
      // Count stays hidden; the group name is still shown.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groupName = widget.event.groupName?.trim().isNotEmpty == true
        ? widget.event.groupName!
        : l10n.groupEventFallbackName;
    final count = _memberCount;

    return _DetailInfoRow(
      icon: FontAwesomeIcons.userGroup,
      tint: widget.tint,
      label: l10n.eventTypeGroup,
      value: groupName,
      subtitle: count == null ? l10n.loadingMembers : l10n.memberCount(count),
    );
  }
}

/// The Feed's sort orders (see `_compareFeedEvents`).
enum _FeedSort { newest, oldest, upcoming, title }
