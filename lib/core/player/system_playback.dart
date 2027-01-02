import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' as media;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/music_models.dart';
import '../settings/app_settings.dart';
import 'listening_progress.dart';
import 'player_controller.dart';
import 'recent_history_sync.dart';
import 'system_artwork.dart';
import 'windows_tray.dart';

/// The foreground activity, background service and media buttons share the
/// same Riverpod container and decoder. No second audio clock or player.
Future<void> initializeSystemPlayback(ProviderContainer root) async {
  if (Platform.isWindows) {
    WindowsSystemTrayBridge.attach(root);
    // The SMTC plugin creates a native MediaPlayer on its first state,
    // even for an empty library. Defer it until the first play request.
    // _connect reads the latest state if the decoder gets ready first.
    late final ProviderSubscription<bool> firstPlay;
    bool started = false;
    void connectIfNeeded() {
      if (started || !root.read(playerControllerProvider).playWhenReady) {
        return;
      }
      started = true;
      firstPlay.close();
      unawaited(_connect(root));
    }

    firstPlay = root.listen(
      playerControllerProvider.select((s) => s.playWhenReady),
      (_, _) => connectIfNeeded(),
    );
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
    media.AudioService.notificationClicked.listen((clicked) {
      if (clicked && root.read(playerControllerProvider).hasTrack) {
        requestExpandPlayerSurface();
      }
    });
  } catch (error) {
    // A missing native media overlay must not prevent opening a library.
    debugPrint('System media controls unavailable: $error');
  }
}

class SystemPlayback extends media.BaseAudioHandler {
  static const customActionToggleLike = 'toggle_like';
  static const customActionRewind15 = 'rewind_15';
  static const customActionForward15 = 'forward_15';

  static const folderQueue = 'folder:queue';
  static const folderNeteaseRecent = 'folder:netease_recent';
  static const folderXimalayaRecent = 'folder:ximalaya_recent';
  static const folderLiked = 'folder:liked';

  SystemPlayback(
    this._root, {
    this.artwork = SystemArtwork.forTrack,
    this.audio,
  }) {
    _state = _root.listen(
      playerControllerProvider,
      _sync,
      fireImmediately: true,
    );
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
  final Map<String, Track> _browsedTracks = {};

  void dispose() {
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
          before?.duration != next.duration ||
          before?.playbackRate != next.playbackRate ||
          before?.isSpokenTrack != next.isSpokenTrack ||
          before?.isLiked(before.currentTrack) !=
              next.isLiked(next.currentTrack),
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
    final repeat = switch (state.repeatMode) {
      PlaybackRepeatMode.repeatOne => media.AudioServiceRepeatMode.one,
      PlaybackRepeatMode.sequential => media.AudioServiceRepeatMode.none,
      _ => media.AudioServiceRepeatMode.all,
    };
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
        (old.speed - state.playbackRate).abs() < 0.01 &&
        (state.position - old.position).abs() <
            const Duration(milliseconds: 520)) {
      return;
    }
    _revision = revision;
    final isSpoken = state.isSpokenTrack;
    final liked = state.isLiked(state.currentTrack);
    final controls = isSpoken
        ? <media.MediaControl>[
            media.MediaControl.custom(
              androidIcon: 'drawable/ic_notif_rewind_15',
              label: '快退 15 秒',
              name: customActionRewind15,
            ),
            playing ? media.MediaControl.pause : media.MediaControl.play,
            media.MediaControl.custom(
              androidIcon: 'drawable/ic_notif_forward_15',
              label: '快进 15 秒',
              name: customActionForward15,
            ),
            media.MediaControl.skipToNext,
          ]
        : <media.MediaControl>[
            media.MediaControl.skipToPrevious,
            playing ? media.MediaControl.pause : media.MediaControl.play,
            media.MediaControl.skipToNext,
            media.MediaControl.custom(
              androidIcon: liked
                  ? 'drawable/ic_notif_heart_filled'
                  : 'drawable/ic_notif_heart_outline',
              label: liked ? '取消喜欢' : '喜欢',
              name: customActionToggleLike,
            ),
          ];
    playbackState.add(
      media.PlaybackState(
        processingState: processing,
        playing: playing,
        speed: state.playbackRate,
        updatePosition: playing ? state.position : _player.timeline.position,
        controls: controls,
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
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    switch (name) {
      case customActionToggleLike:
        if (_current.currentTrack case final track?) {
          await _player.toggleLike(track);
        }
      case customActionRewind15:
        await rewind();
      case customActionForward15:
        await fastForward();
    }
  }

  @override
  Future<void> play() {
    _resume = null;
    _interrupted = false;
    return _player.play();
  }

  @override
  Future<void> pause() {
    _resume = null;
    if (_interrupted) _release();
    _interrupted = false;
    return _player.pause();
  }

  @override
  Future<void> stop() async {
    _player.stop();
  }

  @override
  Future<void> skipToNext() => _player.next();
  @override
  Future<void> skipToPrevious() => _player.previous();
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index >= 0 && index < queue.value.length) {
      await _player.jumpToIndex(_queueStart + index);
    }
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  Duration get _skipStep =>
      _current.currentTrack?.platform == MusicPlatformId.ximalaya
      ? const Duration(seconds: 15)
      : const Duration(seconds: 10);

  @override
  Future<void> fastForward() => seek(_player.timeline.position + _skipStep);
  @override
  Future<void> rewind() => seek(_player.timeline.position - _skipStep);

  @override
  Future<void> setShuffleMode(media.AudioServiceShuffleMode shuffleMode) async {
    if ((shuffleMode != media.AudioServiceShuffleMode.none) !=
        (_current.repeatMode == PlaybackRepeatMode.shuffle)) {
      _player.toggleShuffle();
    }
  }

  @override
  Future<void> setRepeatMode(media.AudioServiceRepeatMode repeatMode) async {
    final next = switch (repeatMode) {
      media.AudioServiceRepeatMode.one => PlaybackRepeatMode.repeatOne,
      media.AudioServiceRepeatMode.none => PlaybackRepeatMode.sequential,
      _ => PlaybackRepeatMode.loopAll,
    };
    if (next != _current.repeatMode) {
      _player.setRepeatMode(next);
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_current.isSpokenTrack) {
      await _player.setPlaybackRate(speed);
    }
  }

  List<Track> _neteaseRecentTracks() {
    final sync = _root.read(recentHistorySyncProvider);
    return mergeNeteaseRecentTracks(
      cloud: sync.neteaseCloudSongs,
      localRecent: _current.recentTracks,
      localTimestamps: _current.localPlayTimestamps,
      limit: 40,
    );
  }

  List<Track> _ximalayaRecentTracks() {
    final seen = <int>{};
    final out = <Track>[];
    for (final t in _current.recentFor(MusicPlatformId.ximalaya)) {
      if (t.id > 0 && seen.add(t.id)) out.add(t);
    }
    for (final e in _root.read(recentHistorySyncProvider).ximalayaCloudHistory) {
      final t = e.toTrack();
      if (t.id > 0 && seen.add(t.id)) out.add(t);
    }
    final resumeAlbums = _root
        .read(listeningProgressProvider)
        .albums
        .values
        .toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    for (final e in resumeAlbums.take(20)) {
      if (e.trackId > 0 && seen.add(e.trackId)) {
        out.add(
          Track(
            id: e.trackId,
            name: e.trackTitle,
            artists: const [ArtistRef(id: 0, name: '喜马拉雅')],
            album: AlbumRef(
              id: e.albumId,
              name: '喜马拉雅有声',
              platform: MusicPlatformId.ximalaya,
            ),
            durationMs: e.durationMs,
            platform: MusicPlatformId.ximalaya,
            orderNo: e.orderNo,
          ),
        );
      }
    }
    return out.take(40).toList(growable: false);
  }

  Future<media.MediaItem> _browsableItem(Track track) async {
    final mediaId = '${track.platform.id}:${track.id}';
    _browsedTracks[mediaId] = track;
    if (_browsedTracks.length > 240) {
      _browsedTracks.remove(_browsedTracks.keys.first);
    }
    final cachedArt = identical(artwork, SystemArtwork.forTrack)
        ? await SystemArtwork.peekCachedForTrack(track)
        : null;
    return media.MediaItem(
      id: mediaId,
      title: track.name,
      album: track.album.name,
      artist: track.artistNames,
      duration: track.duration,
      artUri: cachedArt,
      playable: true,
    );
  }

  ({Track track, List<Track>? queue})? _findTrackByMediaId(String mediaId) {
    final colon = mediaId.indexOf(':');
    if (colon <= 0 || colon >= mediaId.length - 1) return null;
    final platform = MusicPlatformId.fromId(mediaId.substring(0, colon));
    final id = int.tryParse(mediaId.substring(colon + 1));
    if (id == null || id <= 0) return null;

    for (final t in _current.queue) {
      if (t.platform == platform && t.id == id) {
        return (track: t, queue: _current.queue);
      }
    }
    if (platform == MusicPlatformId.netease) {
      final recent = _neteaseRecentTracks();
      for (final t in recent) {
        if (t.id == id) return (track: t, queue: recent);
      }
    } else {
      final recent = _ximalayaRecentTracks();
      for (final t in recent) {
        if (t.id == id) return (track: t, queue: null);
      }
    }
    final liked = _current.likedFor(platform);
    for (final t in liked) {
      if (t.id == id) return (track: t, queue: liked);
    }
    final cached = _browsedTracks[mediaId];
    if (cached != null) return (track: cached, queue: null);
    return null;
  }

  @override
  Future<List<media.MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId == media.AudioService.recentRootId) {
      final latest =
          _current.currentTrack ??
          _current.recentTracks.firstOrNull ??
          _neteaseRecentTracks().firstOrNull ??
          _ximalayaRecentTracks().firstOrNull;
      if (latest == null) return const [];
      return [await _browsableItem(latest)];
    }

    if (parentMediaId == media.AudioService.browsableRootId) {
      final folders = <media.MediaItem>[];
      if (_current.queue.isNotEmpty) {
        folders.add(
          const media.MediaItem(
            id: folderQueue,
            title: '当前播放队列',
            playable: false,
          ),
        );
      }
      if (_neteaseRecentTracks().isNotEmpty) {
        folders.add(
          const media.MediaItem(
            id: folderNeteaseRecent,
            title: '网易云最近播放',
            playable: false,
          ),
        );
      }
      if (_ximalayaRecentTracks().isNotEmpty) {
        folders.add(
          const media.MediaItem(
            id: folderXimalayaRecent,
            title: '喜马拉雅继续收听',
            playable: false,
          ),
        );
      }
      if (_current.likedTracks.isNotEmpty) {
        folders.add(
          const media.MediaItem(
            id: folderLiked,
            title: '我喜欢的音乐',
            playable: false,
          ),
        );
      }
      return folders;
    }

    final List<Track> tracks = switch (parentMediaId) {
      folderQueue => _current.queue.take(40).toList(growable: false),
      folderNeteaseRecent => _neteaseRecentTracks(),
      folderXimalayaRecent => _ximalayaRecentTracks(),
      folderLiked => _current.likedTracks.take(40).toList(growable: false),
      _ => const [],
    };
    if (tracks.isEmpty) return const [];
    return Future.wait(tracks.map(_browsableItem));
  }

  @override
  Future<media.MediaItem?> getMediaItem(String mediaId) async {
    final found = _findTrackByMediaId(mediaId);
    if (found == null) return null;
    return _browsableItem(found.track);
  }

  @override
  Future<void> prepare() async {
    final track = _current.currentTrack;
    if (track == null || _current.streamInfo != null || _current.isLoading) {
      return;
    }
    await _player.prepareTrack(track, queue: _current.queue);
  }

  @override
  Future<void> prepareFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    final found = _findTrackByMediaId(mediaId);
    if (found == null) return;
    await _player.prepareTrack(found.track, queue: found.queue);
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    _resume = null;
    _interrupted = false;
    final found = _findTrackByMediaId(mediaId);
    if (found == null) return;
    final track = found.track;
    if (track.platform == MusicPlatformId.ximalaya && track.album.id > 0) {
      await _player.resumeSpokenEpisode(track);
      return;
    }
    final queue = found.queue;
    if (queue != null && queue.isNotEmpty) {
      final idx = queue.indexOf(track);
      if (identical(queue, _current.queue) && idx >= 0) {
        await _player.jumpToIndex(idx);
      } else {
        await _player.playQueue(queue, initialIndex: idx < 0 ? 0 : idx);
      }
      return;
    }
    await _player.playSingleTrack(track);
  }

  @override
  Future<void> playMediaItem(media.MediaItem mediaItem) =>
      playFromMediaId(mediaItem.id);

  @override
  Future<List<media.MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final primary = _current.isSpokenTrack
        ? MusicPlatformId.ximalaya
        : MusicPlatformId.netease;
    final secondary = primary == MusicPlatformId.netease
        ? MusicPlatformId.ximalaya
        : MusicPlatformId.netease;
    final results = await Future.wait([
      _root
          .read(musicProviderByIdProvider(primary))
          .search(trimmed, limit: 10)
          .then((r) => r.tracks.take(10).toList())
          .catchError((_) => const <Track>[]),
      _root
          .read(musicProviderByIdProvider(secondary))
          .search(trimmed, limit: 10)
          .then((r) => r.tracks.take(10).toList())
          .catchError((_) => const <Track>[]),
    ]);
    final combined = [...results[0], ...results[1]];
    if (combined.isEmpty) return const [];
    return Future.wait(combined.map(_browsableItem));
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    _resume = null;
    _interrupted = false;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      await play();
      return;
    }
    final primary = _current.isSpokenTrack
        ? MusicPlatformId.ximalaya
        : MusicPlatformId.netease;
    final secondary = primary == MusicPlatformId.netease
        ? MusicPlatformId.ximalaya
        : MusicPlatformId.netease;
    for (final platform in [primary, secondary]) {
      try {
        final res = await _root
            .read(musicProviderByIdProvider(platform))
            .search(trimmed, limit: 20);
        if (res.tracks.isNotEmpty) {
          final first = res.tracks.first;
          if (first.platform == MusicPlatformId.ximalaya &&
              first.album.id > 0) {
            await _player.resumeSpokenEpisode(first);
          } else {
            await _player.playQueue(res.tracks);
          }
          return;
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!_current.playWhenReady) await stop();
  }

  @override
  Future<void> onNotificationDeleted() => stop();

  Future<void> unplug() => pause();
  Future<void> interrupt(AudioInterruptionEvent event) async {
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
