import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'spring.dart';

/// Shared by the underlay, the dock and the full-screen player. Through
/// the middle of the drag there is a one-to-one map. At the two stops a
/// short Hermite segment brings the mask's velocity smoothly to zero.
abstract final class SurfaceMotion {
  static const _edge = .052;

  static double progress(double raw) {
    final t = raw.clamp(0.0, 1.0);
    if (t >= _edge && t <= 1 - _edge) return t;
    final unit = math.min(t, 1 - t) / _edge;
    final inset = _edge * unit * unit * (2 - unit);
    return t < .5 ? inset : 1 - inset;
  }

  /// Extra travel affects the physical object, never the opacity or mask.
  /// Both the displacement and its derivative are zero at the handoff.
  static double rebound(double raw) {
    final over = raw - raw.clamp(0.0, 1.0);
    final d = over.abs();
    final softened = 5 * d * d / (d + .005);
    return over.sign * softened / (1 + softened / .038);
  }
}

typedef SurfaceBuilder = Widget Function(
  BuildContext context,
  Rect anchor,
  ValueListenable<double> expansion,
  VoidCallback toggle,
);

/// Leaves a real layout slot in the scaffold. Only the containing overlay owns
/// the animated surface. Dragging never pushes another navigator or cancels
/// the pointer. A local history entry lets system back use the very same path.
class ExpandingSurface extends StatefulWidget {
  const ExpandingSurface({
    super.key,
    required this.child,
    required this.builder,
    this.enabled = true,
    this.onChanged,
    this.expandSignal,
  });

  /// A scrollable that reaches its leading edge can hand its remaining
  /// movement to the very same spring as the cover and collapse button.
  static Drag? pullDown(BuildContext context, Offset globalPosition) {
    final owner = context.getInheritedWidgetOfExactType<_SurfaceScope>()?.owner;
    if (owner == null ||
        owner._drag ||
        !owner.widget.enabled ||
        owner._amount.value < .15) {
      return null;
    }
    owner._start(DragStartDetails(globalPosition: globalPosition));
    return _SurfaceDrag(owner);
  }

  final Widget child;
  final SurfaceBuilder builder;
  final bool enabled;
  final ValueChanged<double>? onChanged;
  final ValueListenable<int>? expandSignal;
  @override
  State<ExpandingSurface> createState() => _ExpandingSurfaceState();
}

class _ExpandingSurfaceState extends State<ExpandingSurface>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController()..show();
  late final SpringValue _amount = SpringValue(
    vsync: this,
    value: 0,
    spring: Springs.player,
    landing: Springs.landing,
    epsilon: .0008,
  )..addListener(_publish);
  void _publish() {
    widget.onChanged?.call(SurfaceMotion.progress(_amount.value));
  }

  LocalHistoryEntry? _back;
  ModalRoute<dynamic>? _route;
  bool _drag = false;
  double _origin = 0;
  double _travel = 1;

  @override
  void initState() {
    super.initState();
    widget.expandSignal?.addListener(_handleExpandSignal);
  }

  @override
  void didUpdateWidget(ExpandingSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expandSignal != widget.expandSignal) {
      oldWidget.expandSignal?.removeListener(_handleExpandSignal);
      widget.expandSignal?.addListener(_handleExpandSignal);
    }
  }

  void _handleExpandSignal() {
    if (!mounted || !widget.enabled) return;
    if (_amount.target < .5) {
      _set(true);
    }
  }

  void _set(bool open, {double? velocity, bool cancelled = false}) {
    if (!mounted) return;
    _drag = false;
    if (open && _back == null) {
      final entry = LocalHistoryEntry(
        impliesAppBarDismissal: false,
        onRemove: () {
          if (_back == null) return;
          _back = null;
          if (mounted) _set(false);
        },
      );
      _back = entry;
      _route = ModalRoute.of(context);
      _route!.addLocalHistoryEntry(entry);
    } else if (!open && _back != null) {
      final entry = _back!;
      _back = null;
      entry.remove();
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _amount.jumpTo(open ? 1 : 0);
    } else {
      final releasedPastStop = open ? _amount.value > 1 : _amount.value < 0;
      _amount.settle(
        open ? 1 : 0,
        velocity: velocity,
        response: cancelled
            ? Springs.cancel
            : releasedPastStop
            ? Springs.landing
            : null,
      );
    }
  }

  void _start(DragStartDetails details) {
    if (!widget.enabled) return;
    _drag = true;
    _origin = _amount.target;
    _amount.jumpTo(_amount.value);
  }

  void _update(DragUpdateDetails details) {
    if (!_drag) return;
    final next = _amount.value - details.delta.dy / _travel;
    final still = MediaQuery.disableAnimationsOf(context);
    _amount.jumpTo(still ? next.clamp(0, 1) : next.clamp(-.1, 1.1));
  }

  void _cancelDrag() {
    if (_drag) _set(_origin > .5, cancelled: true);
  }

  void _end(DragEndDetails details) {
    if (!_drag) return;
    final v = (-(details.primaryVelocity ?? 0) / _travel).clamp(-2.85, 2.85);
    final projected = _amount.value + v * .14;
    final opens = _origin < .5 ? projected > .20 : projected > .68;
    _set(opens, velocity: v);
  }

  @override
  void dispose() {
    widget.expandSignal?.removeListener(_handleExpandSignal);
    final entry = _back;
    _back = null;
    final route = _route;
    if (entry != null && route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) entry.remove();
      });
    }
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (context, info) {
        final bounds = MatrixUtils.transformRect(
          info.childPaintTransform,
          Offset.zero & info.childSize,
        );
        _travel = math.max(120, info.overlaySize.height * .65);
        return SizedBox.fromSize(
          size: info.overlaySize,
          child: Listener(
            // An accepted drag can end on a platform pointer cancellation.
            // Restore the previous destination before an end recognizer runs.
            onPointerCancel: (_) => _cancelDrag(),
            child: GestureDetector(
              behavior: HitTestBehavior.deferToChild,
              onVerticalDragStart: _start,
              onVerticalDragUpdate: _update,
              onVerticalDragEnd: _end,
              onVerticalDragCancel: _cancelDrag,
              child: MediaQuery(
                data: media,
                child: IgnorePointer(
                  ignoring: !widget.enabled,
                  child: _SurfaceScope(
                    owner: this,
                    child: widget.builder(
                      context,
                      bounds,
                      _amount,
                      () => _set(_amount.target < .5),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _SurfaceScope extends InheritedWidget {
  const _SurfaceScope({required this.owner, required super.child});
  final _ExpandingSurfaceState owner;
  @override
  bool updateShouldNotify(_SurfaceScope oldWidget) => oldWidget.owner != owner;
}

class _SurfaceDrag implements Drag {
  _SurfaceDrag(this.owner);
  final _ExpandingSurfaceState owner;
  @override
  void update(DragUpdateDetails details) {
    if (owner.mounted) owner._update(details);
  }

  @override
  void end(DragEndDetails details) {
    if (owner.mounted) owner._end(details);
  }

  @override
  void cancel() {
    if (owner.mounted) owner._cancelDrag();
  }
}
