import 'package:flutter/widgets.dart';

import '../ui/ui.dart';

/// Comes up from the foot of a page on a lively spring and goes back down.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SpringBuilder(
    value: visible ? 1 : 0,
    spring: Springs.lively,
    builder: (context, value, child) =>
        Transform.translate(offset: Offset(0, 36 * (1 - value)), child: child),
    child: SpringFade(visible: visible, child: child),
  );
}

/// Stacked floating bar riser that softly claims and releases vertical space.
class StackedRise extends StatelessWidget {
  const StackedRise({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SpringSize(
    clips: false,
    alignment: Alignment.bottomCenter,
    child: Rise(
      visible: visible,
      child: child == null
          ? null
          : Padding(padding: const EdgeInsets.only(bottom: 10), child: child),
    ),
  );
}

/// Optical LiquidGlass floating capsule/plate with inner press illumination,
/// falling back cleanly to SurfaceLevel.floating when glass is set to Opaque.
class Plate extends StatelessWidget {
  const Plate({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.radius = 24,
    this.isPressed = false,
    this.tintOverride,
    this.opaqueColor,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final double? radius;
  final bool isPressed;
  final Color? tintOverride;
  final Color? opaqueColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final level = SurfaceLevel.floatingOf(colorScheme);
    final radius = this.radius;
    final content = SurfaceScope(
      level: level,
      child: Padding(padding: padding, child: child),
    );
    if (LiquidGlassScope.of(context)) {
      var style = LiquidGlassStyle.pill(colorScheme).copyWith(blur: 4);
      if (tintOverride != null) {
        // The player already supplies a contrast-safe tint over a soft
        // backdrop. One frost pass preserves the rim, lens and dispersion
        // without a second blur atlas or a per-button contrast readback.
        style = style.copyWith(
          tint: tintOverride,
          blur: 7,
          contrast: 0,
          haze: 0,
          hazeBlur: 0,
        );
      }
      return LiquidGlass(
        style: style,
        pressed: isPressed,
        borderRadius: radius == null ? null : BorderRadius.circular(radius),
        shadows: _glassShadows,
        child: content,
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: opaqueColor ?? level.colorOf(colorScheme),
        shape: radius == null ? AppShape.full : AppShape.all(radius),
        shadows: _shadows,
      ),
      child: content,
    );
  }

  static const _shadows = [
    BoxShadow(color: Color(0x33000000), blurRadius: 28, offset: Offset(0, 10)),
  ];

  static const _glassShadows = [
    BoxShadow(color: Color(0x18000000), blurRadius: 18, offset: Offset(0, 6)),
  ];
}
