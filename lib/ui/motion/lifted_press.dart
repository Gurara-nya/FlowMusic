import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// A press belongs to the scrollable for gestures and semantics, and to the
/// nearest route's overlay for paint only. The *same* retained child layer
/// moves; no bitmap, second artwork decode or subtree reparenting is involved.
class LiftedPress extends StatefulWidget {
  const LiftedPress({super.key, required this.child});
  final Widget child;
  @override
  State<LiftedPress> createState() => _LiftedPressState();
}

class _LiftedPressState extends State<LiftedPress> {
  final _portal = OverlayPortalController();
  final _link = _LiftLink();
  final _leader = LayerLink();
  bool _raised = false;
  void _lift(bool raised) {
    if (!mounted || raised == _raised) return;
    setState(() => _raised = raised);
    if (raised) {
      _portal.show();
    } else {
      _portal.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => Positioned.fill(
        child: IgnorePointer(
          child: CompositedTransformFollower(
            link: _leader,
            showWhenUnlinked: false,
            child: _LiftPaint(link: _link),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _leader,
        child: _LiftAnchor(
          link: _link,
          raised: _raised,
          child: RepaintBoundary(
            child: ElasticPress(onLiftChanged: _lift, child: widget.child),
          ),
        ),
      ),
    );
  }
}

class _LiftLink {
  _AnchorBox? source;
}

class _LiftAnchor extends SingleChildRenderObjectWidget {
  const _LiftAnchor({
    required this.link,
    required this.raised,
    required super.child,
  });
  final _LiftLink link;
  final bool raised;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _AnchorBox(link, raised);
  @override
  void updateRenderObject(BuildContext context, _AnchorBox box) =>
      box.raised = raised;
}

class _AnchorBox extends RenderProxyBox {
  _AnchorBox(this.link, this._raised);
  final _LiftLink link;
  bool _raised;
  set raised(bool value) {
    if (value == _raised) return;
    _raised = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    link.source = this;
  }

  @override
  void detach() {
    if (link.source == this) link.source = null;
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_raised) super.paint(context, offset);
  }
}

class _LiftPaint extends LeafRenderObjectWidget {
  const _LiftPaint({required this.link});
  final _LiftLink link;
  @override
  RenderObject createRenderObject(BuildContext context) => _LiftBox(link);
}

class _LiftBox extends RenderBox {
  _LiftBox(this.link);
  final _LiftLink link;
  @override
  bool get alwaysNeedsCompositing => true;
  @override
  void performLayout() {
    size = constraints.biggest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final anchor = link.source;
    final layerChild = anchor?.child;
    if (layerChild == null ||
        !layerChild.attached ||
        !anchor!._raised ||
        !layerChild.hasSize) {
      return;
    }
    context.paintChild(layerChild, offset);
  }
}
