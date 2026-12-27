import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'spring.dart';

/// A glyph that may become another while it is seen: the old one fades over to
/// the new while a lively spring adds a tactile Q-bounce pop on state changes.
class ChangingGlyph extends StatefulWidget {
  const ChangingGlyph(
    this.glyph, {
    super.key,
    this.filled,
    this.size,
    this.color,
  });

  final Glyph glyph;

  /// For something that is on or off: an outline while it is off. As glyphs are
  /// around it when null.
  final bool? filled;
  final double? size;
  final Color? color;

  @override
  State<ChangingGlyph> createState() => _ChangingGlyphState();
}

class _ChangingGlyphState extends State<ChangingGlyph>
    with SingleTickerProviderStateMixin {
  late final SpringValue _pop = SpringValue(
    vsync: this,
    value: 1.0,
    spring: Springs.lively,
    epsilon: 0.002,
  );

  @override
  void didUpdateWidget(covariant ChangingGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.glyph != widget.glyph || oldWidget.filled != widget.filled) &&
        !MediaQuery.disableAnimationsOf(context)) {
      _pop.settle(1.0, velocity: 2.35);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _pop,
    builder: (context, child) => Transform.scale(
      scale: _pop.value.clamp(0.72, 1.28),
      alignment: Alignment.center,
      child: child,
    ),
    child: SpringSwap(
      alignment: Alignment.center,
      resizes: false,
      child: KeyedSubtree(
        key: ValueKey(widget.glyph),
        child: IconTheme.merge(
          data: IconThemeData(size: widget.size, color: widget.color),
          child: switch (widget.filled) {
            final filled? => AnimatedGlyph(glyph: widget.glyph, filled: filled),
            null => GlyphIcon(widget.glyph),
          },
        ),
      ),
    ),
  );
}

/// The same for the glyph on its plate that a row begins with.
class ChangingBadge extends StatelessWidget implements ListLeadingSpace {
  const ChangingBadge(this.glyph, {super.key});

  final Glyph glyph;

  @override
  ListLeadingFit leadingFitIn(BuildContext context) =>
      const ListLeadingFit.badge();

  @override
  Widget build(BuildContext context) => SpringSwap(
    alignment: Alignment.center,
    resizes: false,
    child: KeyedSubtree(
      key: ValueKey(glyph),
      child:
          ListLeadingStyle.maybeOf(context)?.apply(GlyphIcon(glyph)) ??
          GlyphIcon(glyph),
    ),
  );
}
