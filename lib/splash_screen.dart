import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';
import 'liquid_glass_components.dart';
import 'seasonal_theme.dart';
import 'theme_controller.dart';

/// The launch splash of the Android and Windows apps, in the look each
/// person chose: their Light/Dark/System theme, Liquid Glass or Solid
/// style, and the current season, on the same backdrop as the app itself
/// (so it fades straight into the first screen).
///
/// The app icon rises in, two rings ripple out from it, a glint of light
/// crosses its glass and its sun glows; then the name, the tagline and the
/// municipality appear. About 1.7 seconds; it then waits (with a small
/// loading bar) only if the app isn't ready yet. A tap skips the rest.
///
/// The clock starts only once the window has drawn its first frame and the
/// pictures are decoded, and the app's own start-up work is held until then
/// too — so the animation isn't spent behind a window that isn't showing
/// yet, or stutter while start-up competes with it.
///
/// The web build shows the same animation in HTML (web/splash.js and
/// web/splash.css), because it has to play before Flutter has loaded; keep
/// the two in step when changing the look or the timing.
const ImageProvider _icon = ResizeImage(AssetImage('assets/icons/Launcher_app.png'), width: 384);
const ImageProvider _seal = ResizeImage(AssetImage('assets/icons/Municipal_LOGO.png'), width: 96);
const Color _gold = Color(0xFFF2B632);

/// Shows the splash, starts [bootstrap] (the app's start-up work) once the
/// splash is on screen, and shows its result when both are done.
class SplashGate extends StatefulWidget {
  const SplashGate({
    super.key,
    required this.bootstrap,
    required this.themeController,
    required this.buildTheme,
  });

  final Future<Widget> Function() bootstrap;
  final ThemeController themeController;

  /// The app's theme for a brightness and season (main.dart's _buildTheme),
  /// so the splash's colours are the app's.
  final ThemeData Function(Brightness brightness, Season? season) buildTheme;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  Widget? _app;
  Object? _error;
  bool _splashVisible = true;
  bool _bootStarted = false;
  // The app goes into the tree only once the intro has played: building
  // its first screen holds up the UI thread for a moment (most of all in a
  // debug build), which would freeze the animation halfway. Behind the
  // finished, still splash nobody sees that pause.
  bool _introDone = false;
  bool _appDrawn = false;
  bool _drawnScheduled = false;

  void _startBootstrap() {
    if (_bootStarted) return;
    _bootStarted = true;
    widget.bootstrap().then((app) {
      if (mounted) setState(() => _app = app);
    }, onError: (Object error, StackTrace stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
      if (mounted) setState(() => _error = error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = _introDone ? _app : null;
    if (app != null && !_drawnScheduled) {
      _drawnScheduled = true;
      // Fade only after the app has drawn its first frame underneath.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _appDrawn = true);
      });
    }
    final controller = widget.themeController;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (app != null) app,
          if (_splashVisible || _error != null)
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final platform = MediaQuery.platformBrightnessOf(context);
                final brightness = switch (controller.themeMode) {
                  ThemeMode.dark => Brightness.dark,
                  ThemeMode.light => Brightness.light,
                  ThemeMode.system => platform,
                };
                final season = controller.activeSeason;
                return Theme(
                  data: widget.buildTheme(brightness, season),
                  child: AppStyleScope(
                    style: controller.uiStyle,
                    child: SeasonScope(
                      season: season,
                      effects: controller.seasonEffects,
                      child: Material(
                        type: MaterialType.transparency,
                        child: SplashScreen(
                          ready: _appDrawn,
                          failed: _error != null,
                          tagline: lookupAppLocalizations(controller.locale).appTagline,
                          onStarted: _startBootstrap,
                          onIntroDone: () => setState(() => _introDone = true),
                          onFinished: () => setState(() => _splashVisible = false),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// The animation itself, drawn with the surrounding Theme, [AppStyleScope]
/// and [SeasonScope]. [ready] tells it the app underneath can be shown; it
/// calls [onStarted] when its clock starts, [onIntroDone] when the intro
/// has played, and [onFinished] once it has faded out.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.ready,
    required this.onFinished,
    this.onStarted,
    this.onIntroDone,
    this.failed = false,
    this.tagline,
  });

  final bool ready;
  final bool failed;
  final String? tagline;
  final VoidCallback? onStarted;
  final VoidCallback? onIntroDone;
  final VoidCallback onFinished;

  /// When the intro has played through and the splash may leave.
  static const Duration intro = Duration(milliseconds: 1700);
  static const Duration fadeOut = Duration(milliseconds: 360);

  /// The longest the splash waits for the first frame and its pictures
  /// before starting anyway.
  static const Duration startWait = Duration(milliseconds: 700);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this, duration: SplashScreen.intro);
  late final AnimationController _fade = AnimationController(vsync: this, duration: SplashScreen.fadeOut);
  // The "still loading" bar under the tagline, only if start-up runs past
  // the intro.
  late final AnimationController _wait = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  bool _scheduled = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _intro.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      widget.onIntroDone?.call();
      _maybeLeave();
    });
    _fade.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onFinished();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    unawaited(_start());
  }

  Future<void> _start() async {
    final binding = WidgetsBinding.instance;
    final pictures = Future.wait([
      precacheImage(_icon, context),
      precacheImage(_seal, context),
    ]);
    // Until the window is really showing (a Windows window appears with
    // Flutter's first frame) and the icon is decoded — never longer than
    // [SplashScreen.startWait].
    await Future.any([
      Future.wait([binding.waitUntilFirstFrameRasterized, pictures]),
      Future<void>.delayed(SplashScreen.startWait),
    ]);
    if (!mounted) return;
    await binding.endOfFrame;
    if (!mounted) return;
    _started = true;
    widget.onStarted?.call();
    // "Remove animations" in the device's accessibility settings: show the
    // finished splash at once and leave when the app is ready.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _intro.value = 1;
      unawaited(Future<void>.delayed(const Duration(milliseconds: 600), _maybeLeave));
    } else {
      unawaited(_intro.forward());
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(SplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready && !oldWidget.ready) _maybeLeave();
  }

  void _maybeLeave() {
    if (!mounted || widget.failed) return;
    if (!_intro.isCompleted) return;
    if (!widget.ready) {
      if (!_wait.isAnimating) unawaited(_wait.repeat());
      return;
    }
    _wait.stop();
    if (!_fade.isAnimating && !_fade.isCompleted) unawaited(_fade.forward());
  }

  void _skip() {
    if (_started && !_intro.isCompleted) {
      _intro.value = 1;
      _maybeLeave();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _fade.dispose();
    _wait.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final iconSize = math.min(124.0, size.shortestSide * 0.32);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: AnimatedBuilder(
        animation: Listenable.merge([_intro, _fade, _wait]),
        builder: (context, _) {
          final ms = _intro.value * SplashScreen.intro.inMilliseconds;
          final fade = Curves.easeIn.transform(_fade.value);
          final name = _phase(ms, 800, 450, Curves.easeOutCubic);
          final tagline = _phase(ms, 920, 450, Curves.easeOutCubic);
          final footer = _phase(ms, 1100, 450, Curves.easeOut);

          return Opacity(
            opacity: 1 - fade,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const LiquidGlassBackdrop(),
                SafeArea(
                  child: Column(
                    children: [
                      Expanded(
                        // A little above the middle; on a short screen with
                        // large text the block shrinks rather than overflow.
                        child: Align(
                          alignment: const Alignment(0, -0.1),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: math.min(size.width, 480),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(height: iconSize * 0.3),
                                  Transform.scale(
                                    // The icon eases toward the viewer as the splash leaves.
                                    scale: 1 + 0.08 * fade,
                                    child: _AnimatedIcon(ms: ms, size: iconSize, dark: dark, ripple: scheme.primary),
                                  ),
                                  SizedBox(height: iconSize * 0.26),
                                  _Rise(
                                    t: name,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 24),
                                      child: Text(
                                        'eBongabong Calendar',
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.headlineSmall?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (widget.tagline != null) ...[
                                    const SizedBox(height: 4),
                                    _Rise(
                                      t: tagline,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 24),
                                        child: Text(
                                          widget.tagline!,
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 20),
                                  SizedBox(
                                    height: 3,
                                    width: 120,
                                    child: widget.failed
                                        ? null
                                        : AnimatedOpacity(
                                            opacity: _wait.isAnimating ? 1 : 0,
                                            duration: const Duration(milliseconds: 250),
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(2),
                                              child: CustomPaint(
                                                painter: _LoadingBarPainter(
                                                  _wait.value,
                                                  track: scheme.onSurface.withValues(alpha: 0.12),
                                                  bar: scheme.primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                  ),
                                  if (widget.failed)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
                                      child: Text(
                                        'The calendar could not start. Check your '
                                        'connection, then close and reopen the app.',
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Opacity(
                        opacity: footer,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Image(image: _seal, width: 26, height: 26),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  'Municipality of Bongabong, Oriental Mindoro',
                                  style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 0..1 progress of a step that starts at [start] ms and lasts [length] ms.
double _phase(double ms, double start, double length, [Curve curve = Curves.linear]) {
  final t = ((ms - start) / length).clamp(0.0, 1.0);
  return curve.transform(t);
}

/// Fades [child] in while it rises 14 px into place.
class _Rise extends StatelessWidget {
  const _Rise({required this.t, required this.child});

  final double t;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
    );
  }
}

/// The app icon at time [ms]: it rises in with a little overshoot, two
/// rings ripple out from it, a glint crosses its glass and its sun glows.
class _AnimatedIcon extends StatelessWidget {
  const _AnimatedIcon({required this.ms, required this.size, required this.dark, required this.ripple});

  final double ms;
  final double size;
  final bool dark;
  final Color ripple;

  @override
  Widget build(BuildContext context) {
    final appear = _phase(ms, 0, 300);
    final rise = _phase(ms, 0, 650, Curves.easeOutBack);
    final radius = BorderRadius.circular(size * 0.23);

    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RipplePainter(
                [_phase(ms, 450, 700, Curves.easeOut), _phase(ms, 590, 700, Curves.easeOut)],
                color: ripple,
                radius: size * 0.23,
              ),
            ),
          ),
          Positioned.fill(
            child: Opacity(
              opacity: appear,
              child: Transform.translate(
                offset: Offset(0, 22 * (1 - rise)),
                child: Transform.scale(
                  scale: 0.72 + 0.28 * rise,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: dark ? 0.5 : 0.16),
                          blurRadius: 30,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: radius,
                      child: CustomPaint(
                        foregroundPainter: _GlassPainter(
                          sheen: _phase(ms, 550, 650, Curves.easeInOut),
                          sun: _phase(ms, 850, 650),
                        ),
                        child: const Image(image: _icon, fit: BoxFit.cover),
                      ),
                    ),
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

/// Rounded-square rings that grow out from the icon and fade.
class _RipplePainter extends CustomPainter {
  _RipplePainter(this.rings, {required this.color, required this.radius});

  final List<double> rings;
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (final t in rings) {
      if (t <= 0 || t >= 1) continue;
      final grow = 1 + 0.42 * t;
      final rect = Rect.fromCenter(center: center, width: size.width * grow, height: size.height * grow);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius * grow)),
        Paint()
          ..color = color.withValues(alpha: 0.45 * (1 - t))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - t) + 0.5,
      );
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.rings[0] != rings[0] || old.rings[1] != rings[1] || old.color != color;
}

/// On top of the icon: a diagonal glint sweeping across its glass
/// ([sheen] 0..1), and a warm glow over its sun ([sun] 0..1).
class _GlassPainter extends CustomPainter {
  _GlassPainter({required this.sheen, required this.sun});

  final double sheen;
  final double sun;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (sheen > 0 && sheen < 1) {
      final x = -0.6 * w + 2.2 * w * sheen;
      canvas.save();
      canvas.translate(x, 0);
      canvas.skew(-0.45, 0);
      final band = Rect.fromLTWH(0, 0, w * 0.32, size.height);
      canvas.drawRect(
        band,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x00FFFFFF), Color(0x8CFFFFFF), Color(0x00FFFFFF)],
          ).createShader(band),
      );
      canvas.restore();
    }
    if (sun > 0) {
      // Where the icon's sun sits, as a share of its size.
      final center = Offset(w * 0.678, size.height * 0.655);
      final glow = math.sin(sun * math.pi);
      final r = w * (0.12 + 0.08 * sun);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [_gold.withValues(alpha: 0.75 * glow), _gold.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlassPainter old) => old.sheen != sheen || old.sun != sun;
}

class _LoadingBarPainter extends CustomPainter {
  _LoadingBarPainter(this.progress, {required this.track, required this.bar});

  final double progress;
  final Color track;
  final Color bar;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    final w = size.width * 0.4;
    final x = -w + (size.width + w) * Curves.easeInOut.transform(progress);
    canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), Paint()..color = bar);
  }

  @override
  bool shouldRepaint(_LoadingBarPainter old) => old.progress != progress || old.bar != bar;
}
