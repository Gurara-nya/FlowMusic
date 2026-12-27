import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/player/playback_timeline.dart';
import '../../ui/motion/spring.dart';

/// Shared by painting, gestures and semantics. The track excludes the two
/// time labels in the dock. Once expanded, they sit below the same track.
class ProgressGeometry {
  ProgressGeometry(Size size, double expanded, double stampWidth) {
    final lift = Curves.easeInOut.transform(expanded);
    final reserve = math.min(stampWidth + 9, size.width * .34);
    final side = ui.lerpDouble(
      reserve,
      6,
      Curves.easeInOut.transform(((expanded - .45) / .55).clamp(0, 1)),
    )!;
    final cy = ui.lerpDouble(size.height * .5, 13, lift)!;
    line = Rect.fromLTRB(side, cy, math.max(side, size.width - side), cy);
    textY = ui.lerpDouble(
      size.height * .5,
      size.height - 13,
      Curves.easeOut.transform((expanded * 1.36).clamp(0, 1)),
    )!;
    labelRoom = ui.lerpDouble(reserve - 5, size.width * .38, lift)!;
  }
  late final Rect line;
  late final double textY, labelRoom;
  double ratioOf(double x) =>
      line.width <= 0 ? 0 : ((x - line.left) / line.width).clamp(0, 1);
  double xOf(double ratio) => line.left + line.width * ratio.clamp(0, 1);
}

/// Always the same state, including when dragged slowly through the gap
/// between the mini and full transports. Its vsync drives the lyrics too.
class PlaybackProgress extends StatefulWidget {
  const PlaybackProgress({
    super.key,
    required this.timeline,
    required this.expanded,
    required this.onSeek,
    required this.foreground,
    required this.accent,
    required this.trial,
  });
  final PlaybackTimeline timeline;
  final double expanded;
  final ValueChanged<Duration> onSeek;
  final Color foreground, accent;
  final bool trial;
  @override
  State<PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<PlaybackProgress>
    with TickerProviderStateMixin {
  late final Ticker _pulse = createTicker((_) => widget.timeline.tick());
  late final SpringValue _touch = SpringValue(
    vsync: this,
    value: 0,
    spring: Springs.lively,
  );
  // Zero during ordinary playback, scrubbing and native time reports.
  // Only a discrete tap or cancelled drag travels from the last painted
  // point. The time label and the audio command take effect immediately.
  late final _travel = SpringValue(
    vsync: this,
    value: 0,
    spring: const SpringSpec(1000, 1),
    epsilon: .00035,
  );
  final _preview = ValueNotifier<double?>(null);
  final _seconds = ValueNotifier<(int, int)>((0, 0));
  final _labels = _Stamps();
  late Listenable _repaint;
  late int _epoch;
  int? _gestureEpoch;
  bool _reduced = false;

  void _listen() {
    _epoch = widget.timeline.epoch;
    _repaint = Listenable.merge([widget.timeline, _touch, _preview, _travel]);
    widget.timeline.addListener(_time);
    widget.timeline.advancing.addListener(_sync);
    _time();
    _sync();
  }

  void _unlisten(PlaybackTimeline timeline) {
    timeline.removeListener(_time);
    timeline.advancing.removeListener(_sync);
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _travel.jumpTo(0);
  }

  @override
  void didUpdateWidget(PlaybackProgress old) {
    super.didUpdateWidget(old);
    if (widget.timeline != old.timeline) {
      _unlisten(old.timeline);
      _cancel();
      _travel.jumpTo(0);
      _listen();
    }
  }

  @override
  void dispose() {
    _unlisten(widget.timeline);
    _pulse.dispose();
    _travel.dispose();
    _touch.dispose();
    _labels.dispose();
    _preview.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _sync() {
    if (widget.timeline.advancing.value) {
      if (!_pulse.isActive) _pulse.start();
    } else if (_pulse.isActive) {
      _pulse.stop();
    }
  }

  void _time() {
    final line = widget.timeline;
    if (_epoch != line.epoch) {
      _epoch = line.epoch;
      _gestureEpoch = null;
      _preview.value = null;
      _touch.target = 0;
      _travel.jumpTo(0);
    }
    final seconds =
        (_preview.value == null
            ? line.value
            : (_preview.value! * line.durationMs).round()) ~/
        1000;
    if (_seconds.value.$1 != seconds ||
        _seconds.value.$2 != line.durationMs ~/ 1000) {
      _seconds.value = (seconds, line.durationMs ~/ 1000);
    }
  }

  void _start() {
    if (widget.timeline.durationMs <= 0) return;
    _gestureEpoch = widget.timeline.epoch;
    if (!_reduced) _touch.target = 1;
  }

  void _previewAt(double ratio) {
    if (_gestureEpoch != widget.timeline.epoch) return;
    _travel.jumpTo(0);
    _preview.value = ratio;
    _time();
  }

  void _commit(double? ratio) {
    if (ratio != null &&
        _gestureEpoch == widget.timeline.epoch &&
        widget.timeline.durationMs > 0) {
      final target = (ratio * widget.timeline.durationMs).round();
      final from = widget.timeline.ratio + _travel.value;
      final tapped = _preview.value == null;
      widget.onSeek(Duration(milliseconds: target));
      if (tapped) _glideFrom(from);
    }
    _cancel();
  }

  void _glideFrom(double previous) {
    if (_reduced) return;
    final delta = previous - widget.timeline.ratio;
    final speed = _travel.velocity;
    _travel.jumpTo(delta.abs() < .0005 ? 0 : delta);
    if (_travel.value != 0) {
      _travel.settle(0, velocity: speed.clamp(-8.0, 8.0));
    }
  }

  void _cancel() {
    final preview = _preview.value;
    _gestureEpoch = null;
    _preview.value = null;
    if (preview != null) _glideFrom(preview);
    _touch.target = 0;
    _time();
  }

  void _step(int delta) {
    final t = widget.timeline;
    if (t.durationMs <= 0) return;
    widget.onSeek(
      Duration(milliseconds: (t.value + delta * 1000).clamp(0, t.durationMs)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35);
    final style = DefaultTextStyle.of(context).style.copyWith(
      fontSize: 11.5,
      height: 1.1,
      fontWeight: FontWeight.w600,
      color: widget.foreground.withValues(alpha: .78),
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    _labels.configure(style, scaler);
    return LayoutBuilder(
      builder: (context, box) {
        final shape = ProgressGeometry(
          box.biggest,
          widget.expanded,
          _labels.reservedFor(widget.timeline.durationMs),
        );
        final painter = _ProgressPainter(
          timeline: widget.timeline,
          expanded: widget.expanded,
          geometry: shape,
          labels: _labels,
          foreground: widget.foreground,
          accent: widget.accent,
          trial: widget.trial,
          preview: _preview,
          touch: _touch,
          travel: _travel,
          signal: _repaint,
        );
        return ValueListenableBuilder<(int, int)>(
          valueListenable: _seconds,
          builder: (context, times, child) => Semantics(
            slider: true,
            label: '播放进度',
            value:
                '${_stamp(times.$1)} / ${times.$2 == 0 ? "--:--" : _stamp(times.$2)}',
            increasedValue: _stamp(math.min(times.$1 + 5, times.$2)),
            decreasedValue: _stamp(math.max(times.$1 - 5, 0)),
            onIncrease: times.$2 > 0 ? () => _step(5) : null,
            onDecrease: times.$2 > 0 ? () => _step(-5) : null,
            child: child,
          ),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Listener(
              // Flutter can end a winning drag on a pointer cancellation.
              // Clear its destination before the recognizer processes it.
              onPointerCancel: (_) => _cancel(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onTapDown: (_) => _start(),
                onTapUp: (event) =>
                    _commit(shape.ratioOf(event.localPosition.dx)),
                onTapCancel: _cancel,
                onHorizontalDragStart: (event) {
                  _start();
                  if (_gestureEpoch != null) HapticFeedback.selectionClick();
                  _previewAt(shape.ratioOf(event.localPosition.dx));
                },
                onHorizontalDragUpdate: (event) =>
                    _previewAt(shape.ratioOf(event.localPosition.dx)),
                onHorizontalDragEnd: (_) => _commit(_preview.value),
                onHorizontalDragCancel: _cancel,
                child: ClipRect(
                  clipper: const _ProgressPaintBounds(),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: box.biggest,
                      painter: painter,
                      willChange: true,
                    ),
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

/// Tell the glass compositor which optical captures can actually intersect
/// this frequent repaint. The halo needs at most 7 dp beyond either end.
class _ProgressPaintBounds extends CustomClipper<Rect> {
  const _ProgressPaintBounds();
  @override
  Rect getClip(Size size) => (Offset.zero & size).inflate(11);
  @override
  bool shouldReclip(_ProgressPaintBounds oldClipper) => false;
}

String _stamp(int seconds) {
  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return '${minutes.toString().padLeft(2, '0')}:$rest';
}

/// Only the two changed glyph runs are laid out on a second boundary.
class _Stamps {
  final current = TextPainter(textDirection: TextDirection.ltr);
  final total = TextPainter(textDirection: TextDirection.ltr);
  final sample = TextPainter(textDirection: TextDirection.ltr);
  final trial = TextPainter(textDirection: TextDirection.ltr);
  late TextStyle _style;
  TextScaler? _scale;
  int _now = -1, _length = -1;
  void configure(TextStyle style, TextScaler scale) {
    if (_scale == scale && _style == style) return;
    _scale = scale;
    _style = style;
    for (final painter in [current, total, sample, trial]) {
      painter.textScaler = scale;
    }
    _now = _length = -1;
    sample.text = TextSpan(style: style, text: '00:00');
    sample.layout();
    trial.text = TextSpan(style: style, text: '试听');
    trial.layout();
  }

  double reservedFor(int durationMs) =>
      sample.width * (durationMs >= 6000000 ? 1.35 : 1.0);
  void update(int now, int length) {
    if (_now != now) {
      _now = now;
      current.text = TextSpan(style: _style, text: _stamp(now));
      current.layout();
    }
    if (_length != length) {
      _length = length;
      total.text = TextSpan(
        style: _style,
        text: length == 0 ? '--:--' : _stamp(length),
      );
      total.layout();
    }
  }

  void dispose() {
    for (final p in [current, total, sample, trial]) {
      p.dispose();
    }
  }
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter({
    required this.timeline,
    required this.expanded,
    required this.geometry,
    required this.labels,
    required this.foreground,
    required this.accent,
    required this.trial,
    required this.preview,
    required this.touch,
    required this.travel,
    required Listenable signal,
  }) : super(repaint: signal);
  final PlaybackTimeline timeline;
  final double expanded;
  final ProgressGeometry geometry;
  final _Stamps labels;
  final Color foreground, accent;
  final bool trial;
  final ValueListenable<double?> preview;
  final ValueListenable<double> touch, travel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final ratio =
        preview.value ?? (timeline.ratio + travel.value).clamp(0.0, 1.0);
    final ms = preview.value == null
        ? timeline.value
        : (ratio * timeline.durationMs).round();
    labels.update(ms ~/ 1000, timeline.durationMs ~/ 1000);
    final swell = touch.value.clamp(0.0, 1.16);
    final h = 3.3 + 1.5 * expanded + 3.4 * swell;
    final track = geometry.line;
    final x = geometry.xOf(ratio);
    final y = track.top;
    final ink = Color.lerp(accent, foreground, expanded)!;
    final brush = Paint()
      ..strokeWidth = h
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      track.topLeft,
      track.topRight,
      brush..color = foreground.withValues(alpha: .21),
    );
    if (ratio > 0) {
      canvas.drawLine(track.topLeft, Offset(x, y), brush..color = ink);
    }
    if (timeline.durationMs > 0) {
      if (swell > .02) {
        canvas.drawCircle(
          Offset(x, y),
          8 + swell * 4,
          Paint()..color = ink.withValues(alpha: .16 * swell),
        );
      }
      canvas.drawCircle(
        Offset(x, y),
        3.7 + expanded + 2.6 * swell,
        brush..color = ink,
      );
    }
    void label(TextPainter painter, double x, {bool end = false}) {
      final factor = math.min(
        1.0,
        math.max(0, geometry.labelRoom) / math.max(1.0, painter.width),
      );
      canvas.save();
      canvas.translate(
        x - (end ? painter.width * factor : 0),
        geometry.textY - painter.height * .5 * factor,
      );
      canvas.scale(factor);
      painter.paint(canvas, Offset.zero);
      canvas.restore();
    }

    label(labels.current, 0);
    label(labels.total, size.width, end: true);
    if (trial && expanded > .62) {
      final a = ((expanded - .62) / .38).clamp(0, 1);
      final center = Offset(size.width * .5, geometry.textY);
      final area = Rect.fromCenter(
        center: center,
        width: labels.trial.width + 14,
        height: labels.trial.height + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(area, const Radius.circular(7)),
        Paint()..color = const Color(0xffe64e60).withValues(alpha: .64 * a),
      );
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(a.toDouble());
      labels.trial.paint(
        canvas,
        Offset(-labels.trial.width / 2, -labels.trial.height / 2),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter old) =>
      old.geometry != geometry ||
      old.foreground != foreground ||
      old.accent != accent ||
      old.trial != trial ||
      old.timeline != timeline;
}
