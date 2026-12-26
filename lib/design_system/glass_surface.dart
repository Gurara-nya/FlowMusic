import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Liquid / Frosted Glass surface modeled on Coda's `GlassSurface.swift`.
/// Combines backdrop blur, translucent face tint, diagonal specular sheen,
/// 1px directional rim highlight, pointer/finger radial spotlight, and optional
/// volume-preserving press deformation.
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.blurSigma = 24,
    this.interactive = false,
    this.enablePressDeformation = false,
    this.padding,
    this.tintColor,
    this.shadowOpacity,
    this.forceDark,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final bool interactive;
  final bool enablePressDeformation;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final double? shadowOpacity;
  final bool? forceDark;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  Offset? _lightPoint;
  bool _hovering = false;
  bool _pressed = false;
  Offset _dragStretch = Offset.zero;
  Offset? _pressOrigin;

  double get _glow => _pressed ? 1.0 : (_hovering ? 0.45 : 0.0);

  void _handlePointerHover(PointerEvent event) {
    if (!widget.interactive) return;
    setState(() {
      _hovering = true;
      _lightPoint = event.localPosition;
    });
  }

  void _handlePointerExit(PointerEvent _) {
    if (!widget.interactive) return;
    if (_hovering || !_pressed) {
      setState(() {
        _hovering = false;
      });
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!widget.interactive) return;
    setState(() {
      _pressed = true;
      _pressOrigin = event.localPosition;
      _lightPoint = event.localPosition;
      _dragStretch = Offset.zero;
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!widget.interactive || !_pressed) return;
    final origin = _pressOrigin ?? event.localPosition;
    const limit = 0.055;
    final dx = ((event.localPosition.dx - origin.dx) / 360.0).clamp(
      -limit,
      limit,
    );
    final dy = ((event.localPosition.dy - origin.dy) / 360.0).clamp(
      -limit,
      limit,
    );
    setState(() {
      _lightPoint = event.localPosition;
      _dragStretch = Offset(dx, dy);
    });
  }

  void _handlePointerUpOrCancel(PointerEvent _) {
    if (!widget.interactive) return;
    if (_pressed || _dragStretch != Offset.zero) {
      setState(() {
        _pressed = false;
        _dragStretch = Offset.zero;
        _pressOrigin = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark =
        widget.forceDark ?? (Theme.of(context).brightness == Brightness.dark);
    final shadowAlpha = widget.shadowOpacity ?? (isDark ? 0.28 : 0.10);

    final baseScale = (widget.enablePressDeformation && _pressed) ? 1.045 : 1.0;
    final sx = widget.enablePressDeformation
        ? baseScale *
              (1.0 + _dragStretch.dx.abs() - _dragStretch.dy.abs() * 0.5)
        : 1.0;
    final sy = widget.enablePressDeformation
        ? baseScale *
              (1.0 + _dragStretch.dy.abs() - _dragStretch.dx.abs() * 0.5)
        : 1.0;

    Widget surface = Container(
      decoration: BoxDecoration(
        borderRadius: widget.borderRadius,
        boxShadow: shadowAlpha <= 0
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: shadowAlpha),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: widget.borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: widget.blurSigma,
            sigmaY: widget.blurSigma,
          ),
          child: CustomPaint(
            foregroundPainter: _GlassRimAndSpotlightPainter(
              borderRadius: widget.borderRadius,
              isDark: isDark,
              lightPoint: _lightPoint,
              glow: _glow,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: widget.borderRadius,
                color:
                    widget.tintColor ??
                    (isDark
                        ? const Color(0xFF1A1A22).withValues(alpha: 0.62)
                        : Colors.white.withValues(alpha: 0.72)),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [
                          Colors.white.withValues(alpha: 0.10),
                          Colors.white.withValues(alpha: 0.02),
                          Colors.black.withValues(alpha: 0.08),
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.42),
                          Colors.white.withValues(alpha: 0.10),
                          Colors.black.withValues(alpha: 0.02),
                        ],
                ),
              ),
              child: Padding(
                padding: widget.padding ?? EdgeInsets.zero,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.enablePressDeformation) {
      surface = AnimatedContainer(
        duration: Duration(milliseconds: _pressed ? 140 : 260),
        curve: _pressed ? Curves.easeOutCubic : Curves.elasticOut,
        transformAlignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(_dragStretch.dx * 36.0, _dragStretch.dy * 36.0, 0, 1)
          ..scaleByDouble(sx, sy, 1.0, 1.0),
        child: surface,
      );
    }

    if (!widget.interactive) return surface;

    return MouseRegion(
      onHover: _handlePointerHover,
      onExit: _handlePointerExit,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: _handlePointerUpOrCancel,
        onPointerCancel: _handlePointerUpOrCancel,
        child: surface,
      ),
    );
  }
}

class _GlassRimAndSpotlightPainter extends CustomPainter {
  const _GlassRimAndSpotlightPainter({
    required this.borderRadius,
    required this.isDark,
    required this.lightPoint,
    required this.glow,
  });

  final BorderRadius borderRadius;
  final bool isDark;
  final Offset? lightPoint;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect.deflate(0.5));

    // Directional specular rim stroke
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.28 : 0.65),
          Colors.white.withValues(alpha: isDark ? 0.05 : 0.16),
          Colors.white.withValues(alpha: isDark ? 0.15 : 0.34),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, rimPaint);

    // Pointer / touch radial spotlight & rim bloom
    final point = lightPoint;
    if (point != null && glow > 0.01) {
      final radius = math.max(
        48.0,
        math.min(math.max(size.width, size.height), 260.0) * 0.58,
      );
      final spotPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: (isDark ? 0.16 : 0.30) * glow),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: point, radius: radius));
      canvas.drawRRect(rrect, spotPaint);

      final rimBloomPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: (isDark ? 0.55 : 0.88) * glow),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: point, radius: radius * 1.1));
      canvas.drawRRect(rrect, rimBloomPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlassRimAndSpotlightPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.glow != glow ||
        oldDelegate.lightPoint != lightPoint ||
        oldDelegate.borderRadius != borderRadius;
  }
}

/// Circular floating Liquid Glass icon button (Back, Cover Flow toggle, Settings).
class FloatingGlassCircleButton extends StatelessWidget {
  const FloatingGlassCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.diameter = 42,
    this.iconSize = 20,
    this.iconColor,
    this.forceDark,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double diameter;
  final double iconSize;
  final Color? iconColor;
  final bool? forceDark;

  @override
  Widget build(BuildContext context) {
    final btn = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(diameter),
        interactive: true,
        enablePressDeformation: true,
        forceDark: forceDark,
        child: SizedBox(
          width: diameter,
          height: diameter,
          child: Center(
            child: Icon(
              icon,
              size: iconSize,
              color: iconColor ?? Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );

    if (tooltip == null || tooltip!.isEmpty) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}
