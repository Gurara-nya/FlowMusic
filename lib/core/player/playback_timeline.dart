import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// One monotonic presentation clock for the rail, time labels and lyrics.
///
/// The audio device owns the playhead. Between reports the compositor samples
/// a bounded projection. Small errors change its slope for a short period
/// instead of moving a painted frame backwards. Seeks and track boundaries
/// establish a new origin explicitly.
class PlaybackTimeline extends ChangeNotifier implements ValueListenable<int> {
  PlaybackTimeline({int Function()? nowMicros})
    : _now = nowMicros ?? _stopwatchClock();

  static int Function() _stopwatchClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds;
  }

  static const pollInterval = Duration(milliseconds: 180);
  static const _horizon = 380000;
  static const _settling = 280000;
  final int Function() _now;
  final advancing = ValueNotifier<bool>(false);

  int _epoch = 0;
  int _at = 0;
  int _anchor = 0;
  int _length = 0;
  int _drift = 0;
  int _lastDevice = 0;
  bool _playing = false;
  bool _stalled = false;
  int _presented = 0;
  double _rate = 1.0;

  /// Changes on a track boundary, not when switching quality or seeking.
  int get epoch => _epoch;
  double get rate => _rate;
  int get durationMs => _length ~/ 1000;
  @override
  int get value => _presented ~/ 1000;
  double get ratio => _length == 0 ? 0 : _presented / _length;
  Duration get position => Duration(microseconds: _estimate(_now()));

  int _bound(int t) => _length == 0 ? math.max(0, t) : t.clamp(0, _length);

  int _estimate(int now) {
    if (!_playing || _stalled) return _bound(_anchor);
    final wallElapsed = (now - _at).clamp(0, _horizon);
    final mediaElapsed = _rate == 1.0
        ? wallElapsed
        : (wallElapsed * _rate).round();
    final correction = _drift * math.min(wallElapsed, _settling) ~/ _settling;
    return _bound(_anchor + mediaElapsed + correction);
  }

  /// Called at display refresh, never from a build method or a platform query.
  void tick() => _publish(_now());

  void _publish(int now, {bool force = false}) {
    final next = _estimate(now);
    final changed = next != _presented;
    _presented = next;
    advancing.value =
        _playing &&
        !_stalled &&
        now - _at < _horizon &&
        (_length == 0 || next < _length);
    if (changed || force) notifyListeners();
  }

  void reset(Duration duration, {Duration position = Duration.zero}) {
    _epoch++;
    _length = math.max(0, duration.inMicroseconds);
    _playing = false;
    _anchor = _lastDevice = _bound(position.inMicroseconds);
    _drift = 0;
    _stalled = false;
    _at = _now();
    _publish(_at, force: true);
  }

  void setDuration(Duration duration) {
    if (duration.inMicroseconds <= 0 || duration.inMicroseconds == _length) {
      return;
    }
    _length = duration.inMicroseconds;
    _anchor = _bound(_anchor);
    _publish(_now(), force: true);
  }

  void seek(Duration position) {
    _anchor = _lastDevice = _bound(position.inMicroseconds);
    _at = _now();
    _stalled = false;
    _drift = 0;
    _publish(_at, force: true);
  }

  void setPlaying(bool playing) {
    if (playing == _playing) return;
    final now = _now();
    _anchor = _estimate(now);
    _at = now;
    _playing = playing;
    _drift = 0;
    _stalled = false;
    _publish(now);
  }

  void setRate(double rate) {
    final clamped = rate.clamp(0.5, 3.0);
    if ((_rate - clamped).abs() < 0.001) return;
    final now = _now();
    _anchor = _estimate(now);
    _at = now;
    _rate = clamped;
    _drift = 0;
    _publish(now);
  }

  void sample(Duration position) {
    if (position.isNegative) return;
    final now = _now();
    final report = _bound(position.inMicroseconds);
    final visible = _estimate(now);
    final delta = report - visible;
    if (!_playing) {
      // Pause can race the platform by a few milliseconds. Preserve the
      // painted thumb unless the device supplies a materially different time.
      if (delta.abs() > 80000) _anchor = report;
    } else if (delta > 500000 || delta < -900000) {
      // Resync after background suspension or a discontinuity at the source.
      _anchor = report;
      _drift = 0;
      _stalled = false;
    } else {
      _anchor = visible;
      _stalled = report <= _lastDevice && delta < -90000;
      _drift = delta.clamp(-_settling, _settling);
    }
    _lastDevice = report;
    _at = now;
    _publish(now);
  }

  @override
  void dispose() {
    advancing.dispose();
    super.dispose();
  }
}
