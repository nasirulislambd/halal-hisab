import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Soft coloured background behind the whole app (green, lime and yellow glows).
/// Glass-like (blurred) cards sit on top of it.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(color: dark ? AppColors.night : AppColors.paper),
      child: Stack(
        children: [
          _blob(
            const Alignment(-1.3, -1.1),
            dark ? AppColors.brandGreen.withValues(alpha: 0.45) : const Color(0xFFBFE6CF),
            1.25,
          ),
          _blob(
            const Alignment(1.4, -0.35),
            dark ? AppColors.limeGreen.withValues(alpha: 0.18) : const Color(0xFFE2F3C4),
            1.0,
          ),
          _blob(
            const Alignment(1.2, 1.25),
            dark ? AppColors.brandGold.withValues(alpha: 0.14) : const Color(0xFFFFF0BF),
            1.15,
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }

  Widget _blob(Alignment a, Color c, double r) => Positioned.fill(
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(center: a, radius: r, colors: [c, c.withValues(alpha: 0)]),
        ),
      ),
    ),
  );
}

/// Glass card: blurred background, light white tint and a thin white border.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = EdgeInsets.zero,
    this.blur = 22,
    this.opacity,
    this.tint,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final double? opacity;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tint ?? (dark ? Colors.white : Colors.white);
    final a = opacity ?? (dark ? 0.07 : 0.62);
    final br = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: br,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                base.withValues(alpha: a + (dark ? 0.03 : 0.15)),
                base.withValues(alpha: a),
              ],
            ),
            border: Border.all(
              color: dark ? Colors.white.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.9),
            ),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}

/// Light card without blur (for long lists, so the phone does not slow down).
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding = EdgeInsets.zero, this.radius = 22});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.055) : Colors.white.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: dark ? Colors.white.withValues(alpha: 0.08) : Colors.white),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: AppColors.deepGreen.withValues(alpha: 0.04),
                  blurRadius: 18,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Round glass icon button (filter, menu).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.onTap, this.tooltip, this.badge = false});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final btn = Glass(
      radius: 16,
      blur: 16,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 46,
          height: 46,
          // The badge sits on the icon itself (a Badge as big as the button would push the icon aside).
          child: Center(
            child: Badge(
              isLabelVisible: badge,
              backgroundColor: AppColors.limeGreen,
              smallSize: 9,
              child: Icon(icon, color: scheme.onSurface, size: 22),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// iOS-style segmented toggle: a white "pill" slides under the selected part.
class PillToggle<T> extends StatelessWidget {
  const PillToggle({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    this.selectedColor,
    this.selectedTextColor,
    this.dense = false,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final Color? Function(T)? selectedColor;
  final Color? Function(T)? selectedTextColor;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final idx = values.indexOf(selected);
    final h = dense ? 36.0 : 44.0;
    return Container(
      height: h,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.07) : AppColors.deepGreen.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(h / 2),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / values.length;
          final pillColor = selectedColor?.call(selected) ?? (dark ? const Color(0xFF2A3A32) : Colors.white);
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                left: w * idx,
                top: 0,
                bottom: 0,
                width: w,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  decoration: BoxDecoration(
                    color: pillColor,
                    borderRadius: BorderRadius.circular(h / 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? 0.3 : 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final v in values)
                    Expanded(
                      // Screen readers hear "button, selected"; a mouse shows the hand cursor.
                      child: Semantics(
                        button: true,
                        selected: v == selected,
                        inMutuallyExclusiveGroup: true,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(v),
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 200),
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontFamilyFallback: const ['HindSiliguri'],
                                  fontSize: dense ? 13 : 14.5,
                                  fontWeight: v == selected ? FontWeight.w700 : FontWeight.w500,
                                  color: v == selected
                                      ? (selectedTextColor?.call(v) ?? scheme.onSurface)
                                      : scheme.onSurfaceVariant,
                                ),
                                child: Text(label(v), maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                          ),
                        ),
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

/// Big coloured button (green gradient or yellow).
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.gradient,
    this.color,
    this.textColor = Colors.white,
    this.height = 54,
    this.tooltip,
  });

  /// Shown on mouse hover, e.g. the keyboard shortcut in the Windows app.
  final String? tooltip;
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Gradient? gradient;
  final Color? color;
  final Color textColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final bigText = MediaQuery.textScalerOf(context).scale(10) > 12;
    final button = Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: color == null ? (gradient ?? AppColors.greenGradient) : null,
          color: color,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: (color ?? AppColors.brandGreen).withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // With a large phone font the icon steps aside, so the words fit.
                  if (icon != null && !bigText) ...[Icon(icon, color: textColor, size: 22), const SizedBox(width: 8)],
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(color: textColor, fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Section title (small, light)
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
                letterSpacing: 0.2,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Top part of a page (back button and title) on the glass background.
class GlassPage extends StatelessWidget {
  const GlassPage({super.key, required this.title, required this.body, this.actions = const [], this.floating});
  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? floating;

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      // On a wide window (the Windows app) pages keep a readable width in the middle; the title,
      // the page's buttons and its round + button line up with that column, not the window edges.
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButton: floating,
            appBar: AppBar(title: Text(title), actions: [...actions, const SizedBox(width: 8)]),
            body: body,
          ),
        ),
      ),
    );
  }
}
