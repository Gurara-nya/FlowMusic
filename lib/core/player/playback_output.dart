import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart' show AudioSession;
import 'package:audioplayers/audioplayers.dart';

/// A single native source, never reused for another track. Late native events
/// remain bound to the source that produced them.
abstract interface class PlaybackOutput {
  factory PlaybackOutput.native() = _NativeOutput;
  Stream<bool> get playing;
  Stream<Duration> get durations;
  Stream<void> get completed;
  Future<Duration?> open(String url, double volume);
  Future<Duration?> readPosition();
  Future<void> seek(Duration position);
  Future<void> play();
  Future<void> pause();
  Future<void> setVolume(double volume);
  Future<void> setPlaybackRate(double rate);
  Future<void> dispose();
}

class _NativeOutput implements PlaybackOutput {
  // Querying the platform on every vsync costs a round trip even when the
  // playhead has not advanced. PlaybackSession owns a single bounded sampler.
  final _player = AudioPlayer()..positionUpdater = null;
  bool _closed = false;

  @override
  Stream<bool> get playing => _player.onPlayerStateChanged
      .map((state) => state == PlayerState.playing)
      .distinct();

  @override
  Stream<Duration> get durations => _player.onDurationChanged;

  @override
  Stream<void> get completed => _player.onPlayerComplete;

  @override
  Future<Duration?> open(String url, double volume) async {
    if (Platform.isAndroid) {
      // One owner for focus across track boundaries. Otherwise the previous
      // decoder can steal a transient focus gain from the new session.
      await _player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            audioFocus: AndroidAudioFocus.none,
            stayAwake: true,
          ),
        ),
      );
      if (_closed) return null;
    }
    await _player.setReleaseMode(ReleaseMode.stop);
    if (_closed) return null;
    await _player.setVolume(volume);
    if (_closed) return null;
    await _player.setSource(UrlSource(url));
    if (_closed) return null;
    return _player.getDuration();
  }

  @override
  Future<Duration?> readPosition() => _player.getCurrentPosition();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> play() async {
    if (Platform.isAndroid) {
      final focus = await AudioSession.instance;
      if (_closed) return;
      if (!await focus.setActive(true)) throw StateError('系统音频暂时被占用');
    }
    if (!_closed) await _player.resume();
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> setPlaybackRate(double rate) => _player.setPlaybackRate(rate);
  @override
  Future<void> dispose() {
    _closed = true;
    return _player.dispose();
  }
}

/// Owns the streams, transport commands and polling for exactly one load.
/// Native seek completions are asynchronous and not tagged with request IDs.
/// Serialize the actual writes and keep only the newest pending destination.
class PlaybackSession {
  PlaybackSession({
    required this.output,
    required this.pollInterval,
    required this.onDuration,
    required this.onPlaying,
    required this.onSample,
    required this.onCompleted,
    required this.onError,
  }) {
    _subscriptions.addAll([
      output.durations.listen(_duration, onError: _failed),
      output.playing.listen((active) {
        if (_closed || !_ready || _flushing != null) return;
        if (_actual == active) return;
        _actual = _desired = active;
        _publish();
      }, onError: _failed),
      output.completed.listen((_) {
        if (_closed || !_ready || _pending != null || _seeking) return;
        _halt();
        onCompleted();
      }, onError: _failed),
    ]);
  }

  final PlaybackOutput output;
  final Duration pollInterval;
  final void Function(Duration duration) onDuration;
  final void Function(bool playing) onPlaying;
  final void Function(Duration position) onSample;
  final void Function() onCompleted;
  final void Function(Object error) onError;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Timer? _timer;
  bool _closed = false,
      _ready = false,
      _desired = false,
      _actual = false,
      _reading = false,
      _seeking = false;
  int _revision = 0;
  Duration? _pending;
  Duration? _length;
  Duration? _verification;
  int _checks = 0;
  bool _sampleDue = false;
  Future<void>? _flushing;
  Future<void>? _settingVolume;
  double? _volume;
  Future<void>? _settingRate;
  double? _rate;

  void _duration(Duration d) {
    if (_closed || d <= Duration.zero || d == _length) return;
    _length = d;
    onDuration(d);
  }

  Duration _limit(Duration value) {
    if (value.isNegative) return Duration.zero;
    final length = _length;
    return length != null && value > length ? length : value;
  }

  void _failed(Object error) {
    if (_closed) return;
    _halt();
    onError(error);
  }

  void _halt() {
    _revision++;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> open(
    String url,
    double volume, {
    required Duration position,
    required bool playing,
    double rate = 1.0,
  }) async {
    _desired = playing;
    if ((rate - 1.0).abs() > 0.001) _rate = rate;
    if (position > Duration.zero) _pending = position;
    final length = await output.open(url, volume);
    if (_closed) return;
    if (length != null) _duration(length);
    _ready = true;
    if (_volume != null) await setVolume(_volume!);
    if (_rate != null) await setPlaybackRate(_rate!);
    await _schedule();
  }

  Future<void> setPlaybackRate(double rate) {
    _rate = rate;
    if (!_ready || _closed) return Future.value();
    return _settingRate ??= _writeRate();
  }

  Future<void> _writeRate() async {
    await Future<void>.value();
    try {
      while (_rate != null && !_closed) {
        final value = _rate!;
        _rate = null;
        await output.setPlaybackRate(value);
      }
    } finally {
      _settingRate = null;
    }
  }

  Future<void> setVolume(double volume) {
    _volume = volume;
    if (!_ready || _closed) return Future.value();
    return _settingVolume ??= _writeVolume();
  }

  Future<void> _writeVolume() async {
    await Future<void>.value();
    try {
      while (_volume != null && !_closed) {
        final value = _volume!;
        _volume = null;
        await output.setVolume(value);
      }
    } finally {
      _settingVolume = null;
    }
  }

  Future<void> setPlaying(bool playing) {
    _desired = playing;
    return _schedule();
  }

  Future<void> seek(Duration target) {
    _pending = target;
    return _schedule();
  }

  Future<void> _schedule() {
    _halt();
    if (!_ready || _closed) return Future.value();
    return _flushing ??= _drain();
  }

  Future<void> _drain() async {
    // Deferring the first write one microtask coalesces synchronous scrubs.
    await Future<void>.value();
    try {
      while (!_closed) {
        if (_pending case final requested?) {
          final target = _limit(requested);
          _pending = null;
          _seeking = true;
          _verification = null;
          try {
            await output.seek(target);
            _verification = target;
            _checks = 0;
          } catch (_) {
            // A newer request can still succeed after an earlier one failed.
            if (_pending == null) rethrow;
          } finally {
            _seeking = false;
          }
          continue;
        }
        if (_desired == _actual) break;
        final next = _desired;
        if (next) {
          await output.play();
        } else {
          await output.pause();
        }
        _actual = next;
      }
    } catch (_) {
      _desired = _actual;
      // The controller restores the pre-seek head on failure. Do not
      // publish an optimistic sample over that restored position.
      if (!_closed && _actual) {
        _timer = Timer.periodic(pollInterval, (_) => _poll());
      }
      rethrow;
    } finally {
      _flushing = null;
    }
    if (!_closed) _publish();
  }

  void _publish() {
    _halt();
    onPlaying(_actual);
    if (_closed) return;
    if (_actual) {
      _timer = Timer.periodic(pollInterval, (_) => _poll());
    }
    if (_reading) {
      _sampleDue = true;
    } else {
      _poll();
    }
  }

  // Some decoders acknowledge a seek before replacing their cached position.
  // Allow three bounded retries, including on pause when no timer is running.
  // An imprecise *real* seek must still eventually show the device's time.
  bool _accept(Duration? sample) {
    final target = _verification;
    if (target != null) {
      final tolerance =
          const Duration(milliseconds: 260) +
          (_actual ? pollInterval * _checks : Duration.zero);
      if (_checks++ < 3 &&
          (sample == null || (sample - _limit(target)).abs() > tolerance)) {
        if (!_actual) _timer = Timer(pollInterval, _poll);
        return false;
      }
      _verification = null;
    }
    return sample != null;
  }

  Future<void> _poll() async {
    if (_closed || _reading || _flushing != null) return;
    final revision = _revision;
    _reading = true;
    _sampleDue = false;
    Duration? position;
    try {
      final read = await output.readPosition().timeout(
        const Duration(seconds: 2),
      );
      if (read != null && !read.isNegative) position = _limit(read);
    } catch (_) {
      // Keep the bounded clock in place through transient read failures.
    } finally {
      _reading = false;
    }
    if (_closed) return;
    if (revision == _revision && _accept(position)) {
      onSample(position!);
    } else if (_sampleDue) {
      unawaited(_poll());
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _halt();
    for (final subscription in _subscriptions) {
      subscription.cancel().ignore();
    }
    _subscriptions.clear();
    output.dispose().ignore();
  }
}
