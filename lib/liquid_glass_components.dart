import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'seasonal_theme.dart';

bool isDarkContext(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

/// Formats a time as 12-hour with AM/PM (e.g. "9:00 AM"), regardless of the
/// device's 24-hour clock setting. Deliberately does NOT use
/// `TimeOfDay.format(context)`/`MediaQuery.alwaysUse24HourFormat` — some
/// users' phones are set to 24-hour time and find it harder to read, so
/// every time shown in this app is forced to 12-hour format instead of
/// following the device.
String formatTimeOfDay12Hour(TimeOfDay time) {
  final hour12 = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
  final minute = time.minute.toString().padLeft(2, '0');
  final period = time.period == DayPeriod.am ? 'AM' : 'PM';
  return '$hour12:$minute $period';
}

String formatDateTime12Hour(DateTime dateTime) =>
    formatTimeOfDay12Hour(TimeOfDay.fromDateTime(dateTime));

/// A `TextField`/`DropdownButtonFormField` prefix icon, centered inside a
/// fixed-size box. A bare `FaIcon` passed straight to `InputDecoration
/// .prefixIcon` looks inconsistently positioned field-to-field: Font
/// Awesome glyphs don't share Material icons' internal metrics, so each
/// icon's visible shape sits slightly differently within Flutter's default
/// 48x48 prefix box depending on the icon (e.g. `key` vs `envelope`). Pin
/// every field's icon to the same box with [glassFieldIconConstraints] so
/// a stacked form lines up cleanly regardless of which icons it uses.
Widget glassFieldIcon(FaIconData icon, {double size = 16}) {
  return Center(child: FaIcon(icon, size: size));
}

// Fixed (not just minimum) size: a min-only BoxConstraints leaves the max
// unbounded, and Center() inside the prefix-icon slot happily expands to
// fill whatever space that leaves it — which swallowed most of the actual
// text field, blocking taps and typing. Tight constraints keep this an
// icon-sized box, nothing more.
const BoxConstraints glassFieldIconConstraints = BoxConstraints.tightFor(width: 44, height: 44);

/// The app's visual style: the fancy translucent "Liquid Glass" look, or a
/// plain solid palette that renders much faster on low-end phones.
enum UiStyle { liquid, solid }

/// The ring/badge color for an account role ('citizen' | 'lgu_member' |
/// 'admin' | 'superadmin') — citizens get a plain neutral ring, LGU
/// members teal, admins gold (the look superadmins had before the role
/// split), the superadmin purple. Shared by [RoleAvatarFrame] and any
/// plain text label/pill that also wants to match it.
Color roleAccentColor(String role, ColorScheme colorScheme) {
  switch (role) {
    case 'superadmin':
      return const Color(0xFF8E5BD9);
    case 'admin':
      return const Color(0xFFEFB93E);
    case 'lgu_member':
      return const Color(0xFF2DBE8F);
    default:
      return colorScheme.onSurfaceVariant.withValues(alpha: 0.4);
  }
}

/// Human-readable label for an account role, used anywhere the role is
/// spelled out rather than just color-coded (e.g. the Profile page).
String roleLabel(String role) {
  switch (role) {
    case 'superadmin':
      return 'Superadmin';
    case 'admin':
      return 'Admin';
    case 'lgu_member':
      return 'LGU Member';
    default:
      return 'Citizen';
  }
}

FaIconData? _roleBadgeIcon(String role) {
  switch (role) {
    case 'superadmin':
      return FontAwesomeIcons.solidStar;
    case 'admin':
      return FontAwesomeIcons.crown;
    case 'lgu_member':
      return FontAwesomeIcons.shieldHalved;
    default:
      return null;
  }
}

/// Wraps an avatar with a role-colored ring and, for LGU members/admins/
/// the superadmin, a small corner badge icon — a "rank frame" so a
/// person's account role (citizen/LGU member/admin/superadmin) is visible at a glance
/// wherever their avatar shows up (Profile page, the Calendar header, a
/// group's member list), the same way a game shows player rank borders.
/// [child] should already be the fully-built avatar circle (photo or
/// fallback icon) at exactly [size] — this only adds the frame around it.
class RoleAvatarFrame extends StatelessWidget {
  const RoleAvatarFrame({
    super.key,
    required this.role,
    required this.size,
    required this.child,
    this.badgeOnLeft = false,
  });

  final String role;
  final double size;
  final Widget child;

  /// Puts the corner badge at bottom-left instead of the default
  /// bottom-right — for avatars that already have something else pinned
  /// to the bottom-right (e.g. the Profile page's edit-pencil badge).
  final bool badgeOnLeft;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ring = roleAccentColor(role, colorScheme);
    final badgeIcon = _roleBadgeIcon(role);
    final ringWidth = badgeIcon == null ? 1.5 : 2.5;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            padding: EdgeInsets.all(ringWidth + 1),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ring, width: ringWidth),
            ),
            child: ClipOval(child: child),
          ),
          if (badgeIcon != null)
            Positioned(
              left: badgeOnLeft ? -2 : null,
              right: badgeOnLeft ? null : -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: ring,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    width: 1.5,
                  ),
                ),
                child: FaIcon(badgeIcon, size: size * 0.24, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }
}

/// Makes the chosen [UiStyle] available to every glass component without
/// threading it through constructors. Defaults to [UiStyle.liquid] when no
/// scope is present (e.g. in isolated widget tests).
class AppStyleScope extends InheritedWidget {
  const AppStyleScope({super.key, required this.style, required super.child});

  final UiStyle style;

  static UiStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppStyleScope>()?.style ??
      UiStyle.liquid;

  @override
  bool updateShouldNotify(AppStyleScope oldWidget) => oldWidget.style != style;
}

bool isSolidStyle(BuildContext context) => AppStyleScope.of(context) == UiStyle.solid;

/// A frosted backdrop with soft color blobs — the base layer for the
/// iOS 26 "Liquid Glass" look. Adapts its palette to light/dark mode.
class LiquidGlassBackdrop extends StatelessWidget {
  const LiquidGlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = isDarkContext(context);
    // A season swaps the three glow colors; the layout never changes.
    final orbs = SeasonScope.maybeOf(context)?.season?.orbs ??
        const [Color(0xFF2B7FFF), Color(0xFF1F9D65), Color(0xFFFFA726)];

    if (isSolidStyle(context)) {
      // Solid palette: a flat background, no orbs, no blur — the cheapest
      // thing a GPU can draw.
      return ColoredBox(
        color: dark ? const Color(0xFF05070C) : const Color(0xFFF8FCFF),
      );
    }

    // The whole backdrop is static, so it renders once into a cached layer
    // instead of re-blurring the screen every frame.
    return Stack(
      children: [
        RepaintBoundary(
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: dark
                    ? const [
                        Color(0xFF05070C),
                        Color(0xFF0A0D14),
                        Color(0xFF06080D),
                      ]
                    : const [
                        Color(0xFFF8FCFF),
                        Color(0xFFF0F6FB),
                        Color(0xFFF7FBF6),
                      ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          Positioned.fill(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    top: -60,
                    right: -30,
                    child: BlurOrb(color: orbs[0].withValues(alpha: dark ? 0.28 : 0.20), size: 220),
                  ),
                  Positioned(
                    top: 220,
                    left: -50,
                    child: BlurOrb(color: orbs[1].withValues(alpha: dark ? 0.22 : 0.18), size: 200),
                  ),
                  Positioned(
                    bottom: 160,
                    right: 0,
                    child: BlurOrb(color: orbs[2].withValues(alpha: dark ? 0.14 : 0.14), size: 160),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
        ),
        // Outside the cached layer above, so only the few particles repaint.
        const Positioned.fill(child: SeasonEffectLayer()),
      ],
    );
  }
}

class BlurOrb extends StatelessWidget {
  const BlurOrb({super.key, required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(
            color: color,
            blurRadius: 60,
            spreadRadius: 24,
          ),
        ],
      ),
    );
  }
}

/// A frosted glass panel with soft refraction. Adapts contrast to
/// light/dark mode so it reads correctly on either backdrop.
///
/// By default the panel is plain translucency: a real `BackdropFilter` blur
/// on every card forces the GPU to re-blur that region every frame, which
/// makes scrolling lists visibly laggy on phones. Because the backdrop
/// behind panels is a static gradient, translucency looks nearly identical.
/// Set [frosted] only on surfaces that content actually scrolls underneath
/// (the floating tab bar), where one live blur is affordable.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    this.child,
    this.padding = const EdgeInsets.all(18),
    this.borderRadius = 28,
    this.tint,
    this.tintAlpha,
    this.frosted = false,
  });

  final Widget? child;
  final EdgeInsets padding;
  final double borderRadius;
  final Color? tint;
  final double? tintAlpha;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final dark = isDarkContext(context);

    if (isSolidStyle(context)) {
      // Solid palette: opaque cards, light borders, small shadows. Accent
      // tints (selected states, warnings) are blended into the card color
      // so they still read clearly.
      final cardColor = dark ? const Color(0xFF121826) : Colors.white;
      final color = tint == null
          ? cardColor
          : Color.alphaBlend(tint!.withValues(alpha: tintAlpha ?? 0.16), cardColor);

      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.25 : 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: child,
      );
    }

    final baseTint = tint ?? Colors.white;
    final alpha = tintAlpha ?? (dark ? 0.12 : 0.55);

    final panel = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: baseTint.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: dark ? Colors.white.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.75),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08),
            blurRadius: dark ? 28 : 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: child,
    );

    if (!frosted) {
      return panel;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: panel,
      ),
    );
  }
}

/// A rounded, tinted icon badge used on announcement and event cards.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    required this.tint,
    this.size = 46,
    this.iconSize = 19,
  });

  final FaIconData icon;
  final Color tint;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Center(
        child: FaIcon(icon, size: iconSize, color: tint),
      ),
    );
  }
}

class MiniStatChip extends StatelessWidget {
  const MiniStatChip({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            IconBadge(icon: icon, tint: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            FaIcon(
              FontAwesomeIcons.chevronRight,
              size: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// One tab in [LiquidTabBar]: icon + label. The selected background is not
/// drawn here — the bar draws a single pill that slides between tabs, so a
/// tab that is being deselected never fades through its own background.
class TabButton extends StatefulWidget {
  const TabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showDot = false,
  });

  final FaIconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Shows a small notification dot on the icon (e.g. unseen feed items).
  final bool showDot;

  @override
  State<TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<TabButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final dark = isDarkContext(context);
    final selectedColor = Theme.of(context).colorScheme.primary;
    final idleColor =
        dark ? Colors.white.withValues(alpha: 0.55) : Colors.black.withValues(alpha: 0.45);

    return Semantics(
      button: true,
      selected: widget.selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          borderRadius: BorderRadius.circular(24),
          // No ripple, highlight, hover or focus overlay: the sliding pill is
          // the only selection cue. Leaving any of these on let a tinted
          // shape linger on a tab that was just left, which read as a second
          // pressed button (most visible on the light theme).
          splashFactory: NoSplash.splashFactory,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: widget.selected ? 1 : 0),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                final color = Color.lerp(idleColor, selectedColor, t)!;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.scale(
                        scale: 1 + 0.1 * t,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            FaIcon(widget.icon, color: color, size: 20),
                            if (widget.showDot)
                              Positioned(
                                top: -2,
                                right: -4,
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE53935),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: dark ? const Color(0xFF05070C) : Colors.white,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: color,
                              fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The floating, semi-transparent bottom tab bar that hovers above the
/// screen edge rather than sitting flush against it.
class LiquidTabBar extends StatelessWidget {
  const LiquidTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.dotIndices = const {},
  });

  final List<({FaIconData icon, String label})> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  /// Tab indices that should show a notification dot.
  final Set<int> dotIndices;

  @override
  Widget build(BuildContext context) {
    final dark = isDarkContext(context);
    final solid = isSolidStyle(context);
    final primary = Theme.of(context).colorScheme.primary;

    // On the solid light palette the bar itself is white, so a white pill
    // would vanish; tint it with the accent instead.
    final pillColor = dark
        ? Colors.white.withValues(alpha: 0.14)
        : solid
            ? primary.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.92);

    return GlassPanel(
      borderRadius: 30,
      tint: dark ? Colors.black : Colors.white,
      tintAlpha: dark ? 0.32 : 0.55,
      frosted: true,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = items.length;
          final itemWidth = count == 0 ? 0.0 : constraints.maxWidth / count;
          final hasSelection = selectedIndex >= 0 && selectedIndex < count;
          return Stack(
            children: [
              // One pill that slides to the selected tab.
              AnimatedPositioned(
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutCubic,
                top: 0,
                bottom: 0,
                left: hasSelection ? selectedIndex * itemWidth : 0,
                width: itemWidth,
                child: AnimatedOpacity(
                  opacity: hasSelection ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pillColor,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: dark || solid
                          ? null
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: TabButton(
                        icon: items[i].icon,
                        label: items[i].label,
                        selected: i == selectedIndex,
                        onTap: () {
                          if (i != selectedIndex) HapticFeedback.selectionClick();
                          onSelect(i);
                        },
                        showDot: dotIndices.contains(i),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// An [IndexedStack] that animates the page it switches to: the new page
/// fades in while sliding a short way in from the side of the tab that was
/// tapped (from the right when moving to a later tab, from the left when
/// moving back). Every page stays mounted, so scroll positions, form input
/// and live subscriptions survive tab switches exactly as with a plain
/// [IndexedStack]. Honors the system "remove animations" setting.
class AnimatedTabStack extends StatefulWidget {
  const AnimatedTabStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 320),
  });

  final int index;
  final List<Widget> children;
  final Duration duration;

  @override
  State<AnimatedTabStack> createState() => _AnimatedTabStackState();
}

class _AnimatedTabStackState extends State<AnimatedTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  /// +1 when the new page comes in from the right, -1 from the left.
  double _direction = 1;

  @override
  void didUpdateWidget(AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
      return;
    }
    _direction = widget.index > oldWidget.index ? 1 : -1;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        final t = _curve.value;
        // Opacity leads the slide a little so the page is readable before it
        // has fully settled.
        return Opacity(
          opacity: Curves.easeOut.transform(t),
          child: FractionalTranslation(
            translation: Offset(_direction * 0.06 * (1 - t), 0),
            child: child,
          ),
        );
      },
      child: IndexedStack(index: widget.index, children: widget.children),
    );
  }
}

/// Shared full-page shell: liquid glass backdrop, a glass back button and a
/// page title, with the rest of the content scrolling below. This is the
/// only full-page pattern in the app (no `AppBar`) — used for anything
/// pushed via `Navigator.push` outside the main tab shell.
class GlassSubPage extends StatelessWidget {
  const GlassSubPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.floatingActionButton,
    this.bottomOverlay,
    this.scrollController,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  /// Optional floating action button, same as `Scaffold.floatingActionButton`
  /// — for pages that need their own primary action (e.g. an "Add" button),
  /// rather than the usual bottom-of-content `FilledButton`.
  final Widget? floatingActionButton;

  /// Optional widget pinned to the bottom of the page, above the scrolling
  /// content and independent of scroll position — e.g. a "more below" fade
  /// hint. Unlike [children], this does NOT scroll with the list.
  final Widget? bottomOverlay;

  /// Optional controller for the page's internal `ListView`, so a caller can
  /// track scroll position (e.g. to drive [bottomOverlay]'s visibility).
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      floatingActionButton: floatingActionButton,
      body: Stack(
        children: [
          const Positioned.fill(child: LiquidGlassBackdrop()),
          SafeArea(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                Row(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: IconBadge(
                        icon: FontAwesomeIcons.chevronLeft,
                        tint: colorScheme.primary,
                        size: 44,
                        iconSize: 16,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                ...children,
              ],
            ),
          ),
          if (bottomOverlay != null)
            Positioned(left: 0, right: 0, bottom: 0, child: bottomOverlay!),
        ],
      ),
    );
  }
}
