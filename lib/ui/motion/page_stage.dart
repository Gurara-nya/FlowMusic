import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:prism_ui/prism_ui.dart' show LiquidGlassHost, LiquidGlassScope;
import 'package:flutter/widgets.dart';

import 'spring.dart';

/// Keeps every visited page alive and crosses from one to the next: the old
/// page gives way as the new one rides in from its side. A switch made during
/// another picks every page up where it is.
class PageStage extends StatefulWidget {
  const PageStage({
    super.key,
    required this.index,
    required this.itemCount,
    required this.axis,
    required this.pageBuilder,
    this.distance = 36,
    this.retainDuringTransition,
  });

  final int index;
  final int itemCount;
  final Axis axis;
  final double distance;

  /// Expensive, static pages may be painted once for their trip. Leave
  /// incoming data views live so arriving images are visible immediately.
  final bool Function(int index, bool entering)? retainDuringTransition;
  final Widget Function(BuildContext context, int index, bool isActive)
  pageBuilder;

  @override
  State<PageStage> createState() => _PageStageState();
}

class _PageStageState extends State<PageStage>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_tick);
  final _clock = StepClock();
  final _frames = ValueNotifier<int>(0);
  late final _layers = MotionLayers<int>(widget.index);
  late final _offsets = <int, (MotionChannel, MotionChannel)>{
    widget.index: (MotionChannel(0), MotionChannel(0)),
  };

  @override
  void didUpdateWidget(PageStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index &&
        widget.itemCount == oldWidget.itemCount &&
        widget.axis == oldWidget.axis) {
      return;
    }
    final still = MediaQuery.disableAnimationsOf(context);
    final horizontal = widget.axis == Axis.horizontal;
    final direction = (widget.index - oldWidget.index).sign.toDouble();
    final entered = _layers.weights[widget.index];
    if (entered == null || (entered.atRest && entered.opacity == 0)) {
      _offsets[widget.index] = (
        MotionChannel(horizontal ? direction : 0),
        MotionChannel(horizontal ? 0 : direction),
      );
    }
    _layers.retarget(widget.index, snap: still);
    for (final entry in _offsets.entries) {
      final d = (entry.key - widget.index).sign.toDouble();
      entry.value.$1.to(horizontal ? d : 0, snap: still);
      entry.value.$2.to(horizontal ? 0 : d, snap: still);
    }
    if (still) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _clock.reset();
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = _clock.advance(elapsed);
    var moving = _layers.advance(dt, spring: Springs.transition);
    for (final (x, y) in _offsets.values) {
      moving = x.step(dt, Springs.page) || moving;
      moving = y.step(dt, Springs.page) || moving;
    }
    if (!moving) _ticker.stop();
    _frames.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [
      for (final entry in _layers.weights.entries)
        if (entry.key < widget.itemCount) _page(entry.key, entry.value),
    ],
  );

  Widget _page(int index, MotionChannel channel) {
    final active = index == widget.index;
    final (x, y) = _offsets[index]!;
    return ValueListenableBuilder<int>(
      key: ValueKey(index),
      valueListenable: _frames,
      // Navigator, scroll view and controller bindings are not part of the
      // frame loop. They rebuild once when their selected state changes.
      child: ExcludeSemantics(
        excluding: !active,
        child: IgnorePointer(
          ignoring: !active,
          child: RepaintBoundary(
            child: widget.pageBuilder(context, index, active),
          ),
        ),
      ),
      builder: (context, _, child) {
        final parked = !active && channel.atRest;
        return _Parked(
          offstage: parked,
          child: Transform.translate(
            offset: Offset(x.value, y.value) * widget.distance,
            child: _KeptMedia(
              parked: parked,
              child: widget.retainDuringTransition == null
                  ? Fade(opacity: channel.fadeThrough, child: child!)
                  : _PagePicture(
                      opacity: channel.fadeThrough,
                      retain:
                          channel.opacity > .001 &&
                          channel.opacity < .995 &&
                          widget.retainDuringTransition!(index, active),
                      child: child!,
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// The picture belongs to this particular tab and is released before the
/// page parks. Touching an incoming page immediately returns to live paint.
class _PagePicture extends StatefulWidget {
  const _PagePicture({
    required this.retain,
    required this.opacity,
    required this.child,
  });
  final double opacity;
  final bool retain;
  final Widget child;
  @override
  State<_PagePicture> createState() => _PagePictureState();
}

class _PagePictureState extends State<_PagePicture> {
  final _controller = SnapshotController();
  bool _contact = false;
  @override
  void didUpdateWidget(_PagePicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.retain) _contact = false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ui.ImageFilter.isShaderFilterSupported) {
      return Fade(opacity: widget.opacity, child: widget.child);
    }
    final frozen = widget.retain && !_contact;
    _controller.allowSnapshotting = frozen;
    // A retained page is a single image. Blend it directly instead of
    // filtering it offscreen. Keep both wrappers mounted on reversals.
    return Listener(
      onPointerDown: (_) {
        if (_controller.allowSnapshotting) setState(() => _contact = true);
      },
      child: Fade(
        opacity: frozen ? 1 : widget.opacity,
        child: Opacity(
          opacity: frozen ? widget.opacity : 1,
          child: SnapshotWidget(
            mode: SnapshotMode.permissive,
            controller: _controller,
            autoresize: true,
            child: LiquidGlassHost(
              enabled: LiquidGlassScope.of(context),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Gives a page the [MediaQuery] around it, or the one it was left with while
/// it is [parked]: text that gets larger bit by bit would else have every page
/// built anew each time, seen or not.
class _KeptMedia extends StatefulWidget {
  const _KeptMedia({required this.parked, required this.child});

  final bool parked;
  final Widget child;

  @override
  State<_KeptMedia> createState() => _KeptMediaState();
}

class _KeptMediaState extends State<_KeptMedia> {
  MediaQueryData? _kept;

  @override
  Widget build(BuildContext context) {
    final around = MediaQuery.of(context);
    final data = _kept = widget.parked ? _kept ?? around : around;
    return MediaQuery(data: data, child: widget.child);
  }
}

/// Keeps a page that is out of sight in the layout it was left with, as a
/// navigator does with the pages under the topmost one. Following the window,
/// it would only slow down the page that is seen, and its springs stand still.
class _Parked extends Offstage {
  const _Parked({required super.offstage, required super.child});

  @override
  RenderOffstage createRenderObject(BuildContext context) =>
      _RenderParked(offstage: offstage);
}

class _RenderParked extends RenderOffstage {
  _RenderParked({required super.offstage});

  @override
  void performLayout() {
    if (!offstage) {
      super.performLayout();
    }
  }
}
