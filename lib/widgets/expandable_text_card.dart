import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../ui/ui.dart';

/// Physics-driven collapsible/expandable text block.
/// Keeps a single unbroken [RenderParagraph] mounted at all times and smoothly
/// animates its clipped vertical aperture between [collapsedMaxLines] and full
/// height on [Springs.size], with zero RenderObject swaps or single-frame jumps.
class ExpandableTextSection extends StatefulWidget {
  const ExpandableTextSection({
    super.key,
    required this.text,
    this.style,
    this.collapsedMaxLines = 3,
    this.textAlign = TextAlign.start,
    this.expandLabel = '展开简介',
    this.collapseLabel = '收起简介',
    this.accentColor,
  });

  final String text;
  final TextStyle? style;
  final int collapsedMaxLines;
  final TextAlign textAlign;
  final String expandLabel;
  final String collapseLabel;
  final Color? accentColor;

  @override
  State<ExpandableTextSection> createState() => _ExpandableTextSectionState();
}

class _ExpandableTextSectionState extends State<ExpandableTextSection> {
  bool _expanded = false;
  (String, double, int, double, TextStyle)? _measureKey;
  bool _overflows = false;
  double _collapsedHeight = 0;
  double _fullHeight = 0;

  @override
  void didUpdateWidget(covariant ExpandableTextSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _measureKey = null;
    }
  }

  void _ensureMeasured(
    BuildContext context,
    TextStyle effectiveStyle,
    double maxWidth,
  ) {
    if (!maxWidth.isFinite || maxWidth <= 0) {
      _overflows = false;
      return;
    }
    final scaler = MediaQuery.textScalerOf(context);
    final scaleKey = scaler.scale(16);
    final key = (
      widget.text,
      (maxWidth * 2).roundToDouble(),
      widget.collapsedMaxLines,
      scaleKey,
      effectiveStyle,
    );
    if (_measureKey == key) return;

    final dir = Directionality.of(context);
    final collapsedPainter = TextPainter(
      text: TextSpan(text: widget.text, style: effectiveStyle),
      maxLines: widget.collapsedMaxLines,
      textDirection: dir,
      textScaler: scaler,
      textAlign: widget.textAlign,
    )..layout(maxWidth: maxWidth);
    final didExceed = collapsedPainter.didExceedMaxLines;
    final collapsedH = collapsedPainter.height;
    collapsedPainter.dispose();

    double fullH = collapsedH;
    if (didExceed) {
      final fullPainter = TextPainter(
        text: TextSpan(text: widget.text, style: effectiveStyle),
        textDirection: dir,
        textScaler: scaler,
        textAlign: widget.textAlign,
      )..layout(maxWidth: maxWidth);
      fullH = math.max(collapsedH, fullPainter.height);
      fullPainter.dispose();
    }

    _measureKey = key;
    _overflows = didExceed && fullH > collapsedH + 1;
    _collapsedHeight = collapsedH;
    _fullHeight = fullH;
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final effectiveStyle =
        widget.style ??
        AppTextStyle.caption1.of(context).copyWith(
          color: cs.onSurfaceVariant,
          height: 1.52,
        );
    final accent = widget.accentColor ?? cs.primary;
    final centered = widget.textAlign == TextAlign.center;

    return LayoutBuilder(
      builder: (context, box) {
        _ensureMeasured(context, effectiveStyle, box.maxWidth);
        final paragraph = Text(
          widget.text,
          textAlign: widget.textAlign,
          style: effectiveStyle,
        );
        if (!_overflows) {
          return paragraph;
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: Column(
            crossAxisAlignment: centered
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              SpringBuilder(
                value: _expanded ? 1.0 : 0.0,
                spring: Springs.size,
                child: paragraph,
                builder: (context, raw, child) {
                  final t = raw.clamp(0.0, 1.0);
                  final h = ui.lerpDouble(_collapsedHeight, _fullHeight, t)!;
                  final body = ClipRect(
                    clipBehavior: t >= 0.999 ? Clip.none : Clip.hardEdge,
                    child: SizedBox(
                      width: box.maxWidth,
                      height: h,
                      child: OverflowBox(
                        alignment: centered
                            ? Alignment.topCenter
                            : Alignment.topLeft,
                        minWidth: box.maxWidth,
                        maxWidth: box.maxWidth,
                        minHeight: _fullHeight,
                        maxHeight: _fullHeight,
                        child: child,
                      ),
                    ),
                  );
                  if (t >= 0.98) return body;
                  final fadeAlpha = ui.lerpDouble(0.22, 1.0, t)!;
                  return ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (rect) => ui.Gradient.linear(
                      Offset(0, math.max(0, rect.height - 22)),
                      Offset(0, rect.height),
                      [
                        const Color(0xFFFFFFFF),
                        Color.fromRGBO(255, 255, 255, fadeAlpha),
                      ],
                    ),
                    child: body,
                  );
                },
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SpringSize(
                    axis: Axis.horizontal,
                    alignment: centered
                        ? Alignment.center
                        : Alignment.centerLeft,
                    child: ChangingText(
                      _expanded ? widget.collapseLabel : widget.expandLabel,
                      style: AppTextStyle.caption2
                          .of(context, emphasized: true)
                          .copyWith(color: accent),
                    ),
                  ),
                  const SizedBox(width: 3),
                  SpringBuilder(
                    value: _expanded ? 1.0 : 0.0,
                    spring: Springs.layout,
                    builder: (context, turn, child) => Transform.rotate(
                      angle: turn * math.pi,
                      child: child,
                    ),
                    child: GlyphIcon(
                      AppGlyphs.chevronDown,
                      size: 13,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Spring-interpolated selection pill with automatic viewport centering.
class SpringChoicePill extends StatefulWidget {
  const SpringChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    this.compact = false,
    this.autoCenter = true,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;
  final EdgeInsetsGeometry padding;
  final bool compact;
  final bool autoCenter;

  @override
  State<SpringChoicePill> createState() => _SpringChoicePillState();
}

class _SpringChoicePillState extends State<SpringChoicePill> {
  @override
  void didUpdateWidget(covariant SpringChoicePill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.selected && widget.selected && widget.autoCenter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
        Scrollable.maybeOf(context)?.position.ensureVisible(
          context.findRenderObject()!,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final restingBg = SurfaceLevel.card.colorOf(cs);
    final activeBg = cs.primary;
    final restingFg = cs.onSurface;
    final activeFg = cs.onPrimary;
    final baseStyle = (widget.compact
            ? AppTextStyle.caption1
            : AppTextStyle.footnote)
        .of(context, emphasized: true);

    return SpringBuilder(
      value: widget.selected ? 1.0 : 0.0,
      spring: Springs.lively,
      builder: (context, raw, _) {
        final t = raw.clamp(0.0, 1.0);
        // Overshoot above 1.0 on selection gives a subtle Q-jelly bloom while
        // keeping exact 1.0 resting geometry at both 0.0 and 1.0.
        final over = raw > 1.0 ? (raw - 1.0) : 0.0;
        final scale = 1.0 + (over * 0.65).clamp(0.0, 0.075);
        final fill = Color.lerp(restingBg, activeBg, t)!;
        final fg = Color.lerp(restingFg, activeFg, t)!;
        return Transform.scale(
          scale: scale,
          child: LiftedPress(
            child: PressSurface(
              fill: fill,
              shape: AppShape.full,
              onPressed: widget.onPressed == null
                  ? null
                  : () {
                      if (!widget.selected) HapticFeedback.selectionClick();
                      widget.onPressed!();
                    },
              child: Padding(
                padding: widget.padding,
                child: Center(
                  child: Text(
                    widget.label,
                    style: baseStyle.copyWith(color: fg),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
