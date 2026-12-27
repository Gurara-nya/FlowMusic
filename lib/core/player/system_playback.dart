import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' as media;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/music_models.dart';
import '../spoken/site_reader.dart';
import '../spoken/transport.dart';
import '../spoken/ximalaya_site.dart';
import 'player_controller.dart';
import 'system_artwork.dart';

/// The foreground activity, background service and media buttons share the
/// same Riverpod container and decoder. No second audio clock or player.
Future<void> initializeSystemPlayback(ProviderContainer root) async {
  if (Platform.isWindows) {
    // The SMTC plugin creates a native MediaPlayer on its first state,
    // even for an empty library. Defer it until the first play request.
    // _connect reads the latest state if the decoder gets ready first.
    final spoken = root.read(spokenTransportProvider);
    late final ProviderSubscription<bool> firstPlay;
    bool started = false;
    void connectIfNeeded() {
      if (started ||
          (spoken.media == null &&
              !root.read(playerControllerProvider).playWhenReady)) {
        return;
      }
      started = true;
      firstPlay.close();
      spoken.removeListener(connectIfNeeded);
      unawaited(_connect(root));
    }

    firstPlay = root.listen(
      playerControllerProvider.select((s) => s.playWhenReady),
      (_, _) => connectIfNeeded(),
    );
    spoken.addListener(connectIfNeeded);
    connectIfNeeded();
    return;
  }
  if (Platform.isAndroid || Platform.isMacOS || Platform.isIOS) {
    await _connect(root);
  }
}

Future<void> _connect(ProviderContainer root) async {
  try {
    final audio = Platform.isAndroid || Platform.isIOS
        ? await AudioSession.instance
        : null;
    await audio?.configure(
      const AudioSessionConfiguration.music().copyWith(
        androidWillPauseWhenDucked: true,
      ),
    );
    await media.AudioService.init(
      builder: () => SystemPlayback(root, audio: audio),
      config: const media.AudioServiceConfig(
        androidNotificationChannelId: 'com.gurara.flowmusic.playback',
        androidNotificationChannelName: '音乐播放',
        androidNotificationChannelDescription: '流光音乐的播放、切歌和进度控制',
        androidNotificationIcon: 'drawable/ic_stat_flow',
        // Avoid a background foreground-service restart on transient pauses
        // (API 31+). A long pause or explicit stop releases the session.
        androidStopForegroundOnPause: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
  } catch (error) {
    // A missing native media overlay must not prevent opening a library.
    debugPrint('System media controls unavailable: $error');
  }
}

class SystemPlayback extends media.BaseAudioHandler {
  SystemPlayback(
    this._root, {
    this.artwork = SystemArtwork.forTrack,
    this.audio,
  }) {
    _spoken = _root.read(spokenTransportProvider)..addListener(_syncSpoken);
    _state = _root.listen(
      playerControllerProvider,
      _sync,
      fireImmediately: true,
    );
    _syncSpoken();
    _noisy = audio?.becomingNoisyEventStream.listen((_) => unplug());
    _interruption = audio?.interruptionEventStream.listen(interrupt);
  }

  final ProviderContainer _root;
  final AudioSession? audio;
  final Future<Uri?> Function(Track) artwork;
  late final ProviderSubscription<PlaybackState> _state;
  StreamSubscription<void>? _noisy;
  StreamSubscription<AudioInterruptionEvent>? _interruption;
  PlayerController get _player => _root.read(playerControllerProvider.notifier);
  PlaybackState get _current => _root.read(playerControllerProvider);
  int _artToken = 0;
  int _queueStart = 0;
  int _revision = -1;
  int? _resume;
  bool _interrupted = false;
  Timer? _expiry;
  List<Track>? _tracks;
  Track? _track;
  late final SpokenTransport _spoken;
  SpokenMedia? _web;
  Uri? _webArt;

  bool get _spokenOwnsSession => _web != null && !_current.playWhenReady;

  void _syncSpoken() {
    if (_current.playWhenReady) return;
    final next = _spoken.media;
    final old = _web;
    if (next == null) {
      if (old != null) {
        _web = null;
        _webArt = null;
        _artToken++;
        _tracks = null;
        _track = null;
        _revision = -1;
        mediaItem.add(null);
        queue.add(const []);
        playbackState.add(media.PlaybackState());
        _sync(null, _current);
      }
      return;
    }
    if (identical(next, old)) return;
    _expiry?.cancel();
    _resume = null;
    _interrupted = false;
    final changed =
        old == null ||
        old.episode != next.episode ||
        old.title != next.title ||
        old.cover != next.cover;
    _web = next;
    if (changed) {
      _webArt = null;
      _track = null;
      _tracks = null;
      final token = ++_artToken;
      if (next.cover != null) unawaited(_webArtwork(next.cover!, token));
    }
    if (changed || old.duration != next.duration) _showWebItem(next);
    final state = playbackState.value;
    final processing = _spoken.waiting
        ? media.AudioProcessingState.buffering
        : media.AudioProcessingState.ready;
    if (!changed &&
        state.playing == next.playing &&
        state.processingState == processing &&
        (state.position - next.position).abs() <
            const Duration(milliseconds: 1100) &&
        old.seekable == next.seekable &&
        old.hasNext == next.hasNext &&
        old.hasPrevious == next.hasPrevious) {
      return;
    }
    final controls = [
      if (next.hasPrevious) media.MediaControl.skipToPrevious,
      next.playing ? media.MediaControl.pause : media.MediaControl.play,
      if (next.hasNext) media.MediaControl.skipToNext,
      media.MediaControl.stop,
    ];
    playbackState.add(
      media.PlaybackState(
        playing: next.playing,
        processingState: processing,
        updatePosition: next.position,
        controls: controls,
        androidCompactActionIndices: List.generate(
          math.min(3, controls.length - 1),
          (i) => i,
        ),
        systemActions: {
          media.MediaAction.playPause,
          if (next.seekable) ...[
            media.MediaAction.seek,
            media.MediaAction.rewind,
            media.MediaAction.fastForward,
          ],
        },
        queueIndex: 0,
      ),
    );
  }

  Future<void> _webArtwork(String url, int token) async {
    try {
      final art = await SystemArtwork.forSpokenCover(url);
      if (_artToken != token || art == null || _web == null) return;
      _webArt = art;
      _showWebItem(_web!);
      playbackState.add(
        playbackState.value.copyWith(updatePosition: _web!.position),
      );
    } catch (_) {}
  }

  void _showWebItem(SpokenMedia next) {
    final item = media.MediaItem(
      id: 'ximalaya:${next.episode?.id ?? next.title.hashCode}',
      title: next.title,
      artist: '喜马拉雅',
      duration: next.duration,
      artUri: _webArt,
    );
    mediaItem.add(item);
    queue.add([item]);
  }

  Future<void> _webAction(SiteAction op) async {
    await _spoken.invoke(op);
  }

  void dispose() {
    _spoken.removeListener(_syncSpoken);
    _state.close();
    _artToken++;
    _noisy?.cancel();
    _interruption?.cancel();
    _expiry?.cancel();
  }

  static media.MediaItem _item(Track track, {Duration? duration, Uri? art}) =>
      media.MediaItem(
        id: '${track.platform.id}:${track.id}',
        title: track.name,
        album: track.album.name,
        artist: track.artistNames,
        duration: duration ?? track.duration,
        artUri: art,
      );

  void _sync(PlaybackState? before, PlaybackState next) {
    if (_web != null) {
      if (!next.playWhenReady) return;
      _web = null;
      _webArt = null;
      _artToken++;
      _revision = -1;
    }
    final track = next.currentTrack;
    if (track == null || (!next.isLoading && next.streamInfo == null)) {
      if (_track != null) {
        _track = null;
        _tracks = null;
        _artToken++;
        _expiry?.cancel();
        _resume = null;
        _interrupted = false;
        _release();
        mediaItem.add(null);
        queue.add(const []);
        playbackState.add(media.PlaybackState());
      }
      return;
    }
    // Track equality deliberately compares only platform and ID. A fresh
    // response can fill missing names or replace the cover for that same ID.
    if (!identical(_track, track)) {
      _track = track;
      mediaItem.add(_item(track, duration: next.duration));
      unawaited(_setCover(track, ++_artToken));
    } else if (before?.duration != next.duration) {
      mediaItem.add(
        _item(track, duration: next.duration, art: mediaItem.value?.artUri),
      );
    }
    // Keep a window around the playing song. Android parcel limits apply
    // to metadata for a long playlist even if each item has no artwork.
    final index = next.currentIndex;
    final count = math.min(81, next.queue.length);
    if (_tracks != next.queue ||
        index < _queueStart ||
        index >= _queueStart + count ||
        (index - _queueStart < 8 && _queueStart > 0) ||
        (_queueStart + count - index < 8 &&
            _queueStart + count < next.queue.length)) {
      _tracks = next.queue;
      _queueStart = (index - count ~/ 2).clamp(0, next.queue.length - count);
      queue.add([
        for (final song in next.queue.skip(_queueStart).take(count))
          _item(song),
      ]);
    }
    if (before?.playWhenReady != next.playWhenReady ||
        before?.isLoading != next.isLoading) {
      _expiry?.cancel();
      if (!next.playWhenReady) {
        if (!_interrupted) _release();
        if (audio != null) _expiry = Timer(const Duration(minutes: 10), stop);
      }
    }
    _publish(
      next,
      force:
          before?.isPlaying != next.isPlaying ||
          before?.duration != next.duration,
    );
  }

  void _release() {
    audio?.setActive(false).ignore();
  }

  Future<void> _setCover(Track track, int token) async {
    try {
      final uri = await artwork(track);
      if (uri == null || _artToken != token || !identical(_track, track)) {
        return;
      }
      mediaItem.add(_item(track, duration: _current.duration, art: uri));
      // A new SMTC thumbnail resets its timeline. Re-anchor it at the head.
      _publish(_current, force: true);
    } catch (_) {
      // Missing artwork must leave the text and transport usable.
    }
  }

  void _publish(PlaybackState state, {bool force = false}) {
    final old = playbackState.value;
    final playing = state.playWhenReady;
    final processing = state.isLoading || (playing && !state.isPlaying)
        ? media.AudioProcessingState.loading
        : media.AudioProcessingState.ready;
    final repeat = state.repeatMode == PlaybackRepeatMode.repeatOne
        ? media.AudioServiceRepeatMode.one
        : media.AudioServiceRepeatMode.all;
    final shuffle = state.repeatMode == PlaybackRepeatMode.shuffle
        ? media.AudioServiceShuffleMode.all
        : media.AudioServiceShuffleMode.none;
    final index = state.currentIndex - _queueStart;
    final revision = _player.transportRevision;
    // The OS extrapolates between anchors. Publish every seek and transport
    // change, but keep ordinary 180 ms decoder samples off platform channels.
    if (!force &&
        revision == _revision &&
        old.playing == playing &&
        old.processingState == processing &&
        old.queueIndex == index &&
        old.repeatMode == repeat &&
        old.shuffleMode == shuffle &&
        (state.position - old.position).abs() <
            const Duration(milliseconds: 520)) {
      return;
    }
    _revision = revision;
    playbackState.add(
      media.PlaybackState(
        processingState: processing,
        playing: playing,
        updatePosition: playing ? state.position : _player.timeline.position,
        controls: [
          media.MediaControl.skipToPrevious,
          playing ? media.MediaControl.pause : media.MediaControl.play,
          media.MediaControl.skipToNext,
          media.MediaControl.stop,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {
          media.MediaAction.seek,
          media.MediaAction.playPause,
          media.MediaAction.rewind,
          media.MediaAction.fastForward,
          media.MediaAction.skipToQueueItem,
          media.MediaAction.setRepeatMode,
          media.MediaAction.setShuffleMode,
        },
        queueIndex: index,
        repeatMode: repeat,
        shuffleMode: shuffle,
      ),
    );
  }

  @override
  Future<void> play() {
    _resume = null;
    _interrupted = false;
    if (_spokenOwnsSession) return _webAction(SiteAction.play);
    return _player.play();
  }

  @override
  Future<void> pause() {
    _resume = null;
    if (_interrupted) _release();
    _interrupted = false;
    if (_spokenOwnsSession) return _webAction(SiteAction.pause);
    return _player.pause();
  }

  @override
  Future<void> stop() async {
    if (_spokenOwnsSession) {
      if (_spoken.media?.playing == true) await _webAction(SiteAction.pause);
      _root.read(spokenWindowProvider.notifier).close();
      _spoken.detach();
      return;
    }
    _player.stop();
  }

  @override
  Future<void> skipToNext() =>
      _spokenOwnsSession ? _webAction(SiteAction.next) : _player.next();
  @override
  Future<void> skipToPrevious() =>
      _spokenOwnsSession ? _webAction(SiteAction.previous) : _player.previous();
  @override
  Future<void> skipToQueueItem(int index) async {
    if (_spokenOwnsSession) return;
    if (index >= 0 && index < queue.value.length) {
      await _player.jumpToIndex(_queueStart + index);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (_spokenOwnsSession) {
      await _spoken.seek(position.inSeconds);
      return;
    }
    await _player.seek(position);
  }

  Duration get _head => _web?.position ?? _player.timeline.position;
  @override
  Future<void> fastForward() => seek(_head + const Duration(seconds: 10));
  @override
  Future<void> rewind() => seek(_head - const Duration(seconds: 10));
  @override
  Future<void> setShuffleMode(media.AudioServiceShuffleMode shuffleMode) async {
    if (_spokenOwnsSession) return;
    if ((shuffleMode != media.AudioServiceShuffleMode.none) !=
        (_current.repeatMode == PlaybackRepeatMode.shuffle)) {
      _player.toggleShuffle();
    }
  }

  @override
  Future<void> setRepeatMode(media.AudioServiceRepeatMode repeatMode) async {
    if (_spokenOwnsSession) return;
    final one = repeatMode == media.AudioServiceRepeatMode.one;
    if (one != (_current.repeatMode == PlaybackRepeatMode.repeatOne)) {
      _player.toggleRepeatOne();
    }
  }

  @override
  Future<void> onTaskRemoved() async {
    if (_spokenOwnsSession || !_current.playWhenReady) await stop();
  }

  @override
  Future<void> onNotificationDeleted() => stop();

  Future<void> unplug() => pause();
  Future<void> interrupt(AudioInterruptionEvent event) async {
    if (_spokenOwnsSession) {
      if (event.begin && _web!.playing) await pause();
      return;
    }
    if (event.begin) {
      if (event.type == AudioInterruptionType.unknown) {
        await pause();
      } else if (_current.playWhenReady) {
        _interrupted = true;
        final paused = _player.pause();
        _resume = _player.transportRevision;
        await paused;
      }
      return;
    }
    final ticket = _resume;
    _resume = null;
    _interrupted = false;
    if (ticket != null &&
        ticket == _player.transportRevision &&
        !_current.playWhenReady &&
        event.type != AudioInterruptionType.unknown) {
      await play();
    } else if (!_current.playWhenReady) {
      _release();
    }
  }
}
