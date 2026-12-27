part of 'spring.dart';

/// Retargeting changes only the destination. Both the value and its derivative
/// belong to the visible layer, even when a departing layer is selected again.
class MotionChannel {
  MotionChannel(this.destination);
  final _offset = SpringScalar();
  double destination;
  double get value => destination + _offset.x;
  double get opacity => value.clamp(0.0, 1.0);

  /// A cutoff leaves a blank frame if a third destination interrupts
  /// the handoff. This continuous transfer costs dim, overlapping tails
  /// more than the leading page, without ever erasing a live layer.
  double get fadeThrough => opacity * (.33 + .67 * opacity);

  bool get atRest => _offset.isAtRest;
  void to(double next, {bool snap = false}) {
    if (snap) {
      _offset.stop();
    } else {
      _offset.x += destination - next;
    }
    destination = next;
  }

  bool step(double dt, SpringSpec spec) =>
      _offset.step(dt, spec, epsilon: .00065);
}

/// A single clock for all surfaces involved in a change. Map order is paint
/// order and stays fixed during a reversal. No extra copy of an exiting
/// subtree is created when the user goes A → B → A.
class MotionLayers<K extends Object> {
  MotionLayers(this.active) : weights = {active: MotionChannel(1)};
  K active;
  final Map<K, MotionChannel> weights;
  void retarget(K key, {bool snap = false}) {
    active = key;
    weights.putIfAbsent(key, () => MotionChannel(0));
    for (final slot in weights.entries) {
      slot.value.to(slot.key == key ? 1 : 0, snap: snap);
    }
  }

  bool advance(double dt, {SpringSpec spring = Springs.fade}) {
    var any = false;
    for (final state in weights.values) {
      any = state.step(dt, spring) || any;
    }
    return any;
  }

  void prune() {
    weights.removeWhere((key, state) => key != active && state.atRest);
  }
}

class _MotionSwap extends StatefulWidget {
  const _MotionSwap({
    required this.duration,
    required this.alignment,
    required this.lift,
    required this.fadeThrough,
    required this.child,
  });
  final Duration duration;
  final AlignmentGeometry alignment;
  final double lift;
  final bool fadeThrough;
  final Widget child;
  @override
  State<_MotionSwap> createState() => _MotionSwapState();
}

typedef _Identity = (Type, Key?);

class _MotionSwapState extends State<_MotionSwap>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_tick);
  final _clock = StepClock();
  _Identity get _key => (widget.child.runtimeType, widget.child.key);
  late final _views = <_Identity, Widget>{_key: widget.child};
  late final _layers = MotionLayers<_Identity>(_key);
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) _finish();
  }

  void _finish() {
    _ticker.stop();
    _layers.retarget(_key, snap: true);
    _prune();
  }

  void _prune() {
    _layers.prune();
    _views.removeWhere((key, _) => !_layers.weights.containsKey(key));
  }

  @override
  void didUpdateWidget(_MotionSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _views[_key] = widget.child;
    if (_still || widget.duration == Duration.zero) {
      _finish();
    } else if (_layers.active != _key) {
      _layers.retarget(_key);
      if (!_ticker.isActive) {
        _clock.reset();
        _ticker.start();
      }
    }
  }

  void _tick(Duration elapsed) {
    final dt =
        _clock.advance(elapsed) * 260000 / widget.duration.inMicroseconds;
    final moving = _layers.advance(
      dt,
      spring: widget.fadeThrough ? Springs.transition : Springs.fade,
    );
    if (!moving) _ticker.stop();
    setState(_prune);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slots = _layers.weights;
    return _SwapStack(
      alignment: widget.alignment,
      active: slots.keys.toList().indexOf(_layers.active),
      children: [
        for (final entry in slots.entries)
          KeyedSubtree(
            key: ValueKey(entry.key),
            child: Fade(
              opacity: widget.fadeThrough
                  ? entry.value.fadeThrough
                  : entry.value.opacity,
              child: widget.lift == 0
                  ? _views[entry.key]
                  : Transform.translate(
                      offset: Offset(
                        0,
                        widget.lift * (1 - entry.value.opacity),
                      ),
                      child: _views[entry.key],
                    ),
            ),
          ),
      ],
    );
  }
}
