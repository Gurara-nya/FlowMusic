import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/drag_back.dart';

typedef PullStart = Drag? Function(BuildContext context, Offset origin);

/// Only a real drag can leave the list. A fling hitting the top, a wheel or
/// an overscroll during layout must never dismiss a route.
class PullDownController extends ScrollController {
  PullDownController({this.onPull = _pullRoute});

  final PullStart onPull;

  static Drag? _pullRoute(BuildContext context, Offset origin) {
    final route = ModalRoute.of(context);
    return route is DragBackRouteMixin
        ? route.beginVerticalDragBack(origin)
        : null;
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _PullPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    onPull: onPull,
  );
}

class _PullPosition extends ScrollPositionWithSingleContext {
  _PullPosition({
    required super.physics,
    required super.context,
    required super.oldPosition,
    required this.onPull,
  });

  final PullStart onPull;

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    if (axisDirection != AxisDirection.down ||
        details.kind == PointerDeviceKind.trackpad ||
        details.kind == PointerDeviceKind.mouse) {
      return super.drag(details, dragCancelCallback);
    }
    final sequence = _PullDrag(this);
    sequence.scroll = super.drag(details, () {
      sequence.interrupt();
      dragCancelCallback();
    });
    return sequence;
  }
}

class _PullDrag implements Drag {
  _PullDrag(this.position);

  final _PullPosition position;
  late final Drag scroll;
  Drag? pull;
  double _distance = 0;

  DragUpdateDetails _delta(DragUpdateDetails event, double dy) =>
      DragUpdateDetails(
        delta: Offset(0, dy),
        primaryDelta: dy,
        globalPosition: event.globalPosition,
        localPosition: event.localPosition,
        sourceTimeStamp: event.sourceTimeStamp,
      );

  @override
  void update(DragUpdateDetails details) {
    final dy = details.delta.dy;
    if (pull case final active?) {
      // A reversal beyond the starting edge immediately becomes an upward
      // scroll. Never apply the same delta to the page and the list.
      final remaining = _distance + dy;
      if (remaining > 0) {
        _distance = remaining;
        active.update(details);
      } else {
        active.update(_delta(details, -_distance));
        interrupt();
        if (remaining < 0) scroll.update(_delta(details, remaining));
      }
      return;
    }
    final left = position.extentBefore;
    if (dy <= left || position.pixels < position.minScrollExtent) {
      scroll.update(details);
      return;
    }
    // Split even a large frame at the actual leading edge. Route motion
    // starts at that edge, not where the original drag began.
    final excess = dy - left;
    pull = position.onPull(
      position.context.storageContext,
      details.globalPosition - Offset(0, excess),
    );
    if (pull == null) {
      scroll.update(details);
      return;
    }
    if (left > 0) position.applyUserOffset(left);
    _distance = excess;
    pull!.update(_delta(details, excess));
  }

  @override
  void end(DragEndDetails details) {
    final target = pull;
    if (target == null) {
      scroll.end(details);
      return;
    }
    // Cancelling the child can synchronously dispose its drag and call
    // interrupt(), so capture the distance before the hand-off.
    final distance = _distance;
    pull = null;
    scroll.cancel();
    // A quick list fling may leave just a pixel of overscroll. Its
    // inherited velocity alone must not close the whole surface.
    if (distance < 18) {
      target.cancel();
    } else {
      target.end(details);
    }
    _distance = 0;
  }

  void interrupt() {
    final target = pull;
    pull = null;
    _distance = 0;
    target?.cancel();
  }

  @override
  void cancel() {
    interrupt();
    scroll.cancel();
  }
}
