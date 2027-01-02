import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/messages.dart';
import '../../design_system/artwork_palette.dart';
import '../library/saved_collections.dart';
import '../models/lyric_models.dart';
import '../models/music_models.dart';
import '../providers/music_provider.dart';
import '../settings/app_settings.dart';
import 'listening_progress.dart';
import 'playback_output.dart';
import 'playback_timeline.dart';

typedef AlbumQueueContinuation = ({
  int albumId,
  int totalCount,
  int nextPage,
  int pageSize,
  bool ascending,
});

enum PlaybackRepeatMode {
  loopAll('列表循环'),
  repeatOne('单曲循环'),
  shuffle('随机播放'),
  sequential('顺序播放');

  const PlaybackRepeatMode(this.label);
  final String label;

  static PlaybackRepeatMode fromName(String? raw) {
    for (final mode in PlaybackRepeatMode.values) {
      if (mode.name == raw) return mode;
    }
    return PlaybackRepeatMode.loopAll;
  }
}

@immutable
class PlaybackState {
  const PlaybackState({
    this.currentTrack,
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.playWhenReady = false,
    this.isLoading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 0.85,
    this.playbackRate = 1.0,
    this.repeatMode = PlaybackRepeatMode.loopAll,
    this.streamInfo,
    this.lyrics = ParsedLyrics.empty,
    this.isLoadingLyrics = false,
    this.comments = const [],
    this.isLoadingComments = false,
    this.errorMessage,
    this.requiresXimalayaLogin = false,
    this.sleepStopAfterCurrent = false,
    this.sleepRemainingMinutes,
    this.likedTracks = const [],
    this.recentTracks = const [],
    this.localPlayTimestamps = const {},
  });

  final Track? currentTrack;
  final List<Track> queue;
  final int currentIndex;
  final bool isPlaying;

  /// Intent survives asynchronous loading, output preparation and interruptions.
  final bool playWhenReady;
  final bool isLoading;
  final Duration position;
  final Duration duration;
  final double volume;
  final double playbackRate;
  final PlaybackRepeatMode repeatMode;
  final SongStreamInfo? streamInfo;
  final ParsedLyrics lyrics;
  final bool isLoadingLyrics;
  final List<SongComment> comments;
  final bool isLoadingComments;
  final String? errorMessage;
  final bool requiresXimalayaLogin;
  final bool sleepStopAfterCurrent;
  final int? sleepRemainingMinutes;
  final List<Track> likedTracks;
  final List<Track> recentTracks;
  final Map<String, int> localPlayTimestamps;

  bool get hasTrack => currentTrack != null;
  bool get isSpokenTrack => currentTrack?.platform == MusicPlatformId.ximalaya;
  bool get hasSleepTimer =>
      sleepStopAfterCurrent ||
      (sleepRemainingMinutes != null && sleepRemainingMinutes! > 0);

  bool isLiked(Track? track) {
    if (track == null) return false;
    return likedTracks.contains(track);
  }

  List<Track> likedFor(MusicPlatformId platform) =>
      likedTracks.where((t) => t.platform == platform).toList(growable: false);

  List<Track> recentFor(MusicPlatformId platform) =>
      recentTracks.where((t) => t.platform == platform).toList(growable: false);

  double get progressRatio {
    final total = duration.inMilliseconds;
    if (total <= 0) return 0.0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  PlaybackState copyWith({
    Track? currentTrack,
    List<Track>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? playWhenReady,
    bool? isLoading,
    Duration? position,
    Duration? duration,
    double? volume,
    double? playbackRate,
    PlaybackRepeatMode? repeatMode,
    SongStreamInfo? streamInfo,
    bool clearStreamInfo = false,
    ParsedLyrics? lyrics,
    bool? isLoadingLyrics,
    List<SongComment>? comments,
    bool? isLoadingComments,
    String? errorMessage,
    bool? requiresXimalayaLogin,
    bool clearError = false,
    bool? sleepStopAfterCurrent,
    int? sleepRemainingMinutes,
    bool clearSleepMinutes = false,
    List<Track>? likedTracks,
    List<Track>? recentTracks,
    Map<String, int>? localPlayTimestamps,
  }) {
    return PlaybackState(
      currentTrack: currentTrack ?? this.currentTrack,
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      playWhenReady: playWhenReady ?? this.playWhenReady,
      isLoading: isLoading ?? this.isLoading,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      playbackRate: playbackRate ?? this.playbackRate,
      repeatMode: repeatMode ?? this.repeatMode,
      streamInfo: clearStreamInfo ? null : (streamInfo ?? this.streamInfo),
      lyrics: lyrics ?? this.lyrics,
      isLoadingLyrics: isLoadingLyrics ?? this.isLoadingLyrics,
      comments: comments ?? this.comments,
      isLoadingComments: isLoadingComments ?? this.isLoadingComments,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      requiresXimalayaLogin: clearError
          ? false
          : (requiresXimalayaLogin ?? this.requiresXimalayaLogin),
      sleepStopAfterCurrent:
          sleepStopAfterCurrent ?? this.sleepStopAfterCurrent,
      sleepRemainingMinutes: clearSleepMinutes
          ? null
          : (sleepRemainingMinutes ?? this.sleepRemainingMinutes),
      likedTracks: likedTracks ?? this.likedTracks,
      recentTracks: recentTracks ?? this.recentTracks,
      localPlayTimestamps: localPlayTimestamps ?? this.localPlayTimestamps,
    );
  }
}

final audioEngineEnabledProvider = Provider<bool>((ref) => true);
final playbackOutputFactoryProvider = Provider<PlaybackOutput Function()>(
  (ref) => PlaybackOutput.native,
);

final playerControllerProvider =
    NotifierProvider<PlayerController, PlaybackState>(PlayerController.new);

/// Incremented when an OS media notification or home-screen widget tap requests
/// expanding the NowPlayingPage sheet into full view.
final ValueNotifier<int> playerSurfaceExpandSignal = ValueNotifier<int>(0);

void requestExpandPlayerSurface() {
  playerSurfaceExpandSignal.value++;
}

/// These snapshots deliberately exclude the playback clock. Only a seek bar
/// or a lyric painter should invalidate when the audio engine reports a tick.
final playerPresentationProvider = Provider<PlaybackState>((ref) {
  ref.watch(
    playerControllerProvider.select(
      (s) => (
        s.currentTrack,
        s.queue,
        s.currentIndex,
        s.isPlaying,
        s.isLoading,
        s.duration,
        s.playbackRate,
        s.repeatMode,
        s.streamInfo,
        s.lyrics,
        s.isLoadingLyrics,
        s.comments,
        s.isLoadingComments,
        s.errorMessage,
        s.requiresXimalayaLogin,
        s.sleepStopAfterCurrent,
        s.sleepRemainingMinutes,
        s.likedTracks,
      ),
    ),
  );
  return ref.read(playerControllerProvider);
});

final libraryPresentationProvider = Provider<PlaybackState>((ref) {
  ref.watch(
    playerControllerProvider.select(
      (s) => (
        s.currentTrack,
        s.likedTracks,
        s.recentTracks,
        s.localPlayTimestamps,
      ),
    ),
  );
  return ref.read(playerControllerProvider);
});

class PlayerController extends Notifier<PlaybackState> {
  static const _kLikedKey = 'flow_local_liked_tracks_v1';
  static const _kRecentKey = 'flow_local_recent_tracks_v1';
  static const _kRecentTsKey = 'flow_local_recent_ts_v1';
  static const _kLastSessionKey = 'flow_last_playback_session_v1';
  static const _kVolumeKey = 'flow_player_volume_v1';
  static const _kRepeatModeKey = 'flow_player_repeat_mode_v1';
  static const _kLegacySpokenShelfKey = 'flow_spoken_shelf_v1';
  static const _kLegacyEpisodesMigratedKey = 'flow_spoken_episodes_migrated_v2';
  static final RegExp _titleOrderPattern = RegExp(
    r'第\s*(\d+)\s*[集章节回话期]',
  );

  PlaybackSession? _session;
  late PlaybackTimeline timeline;
  int _loadGeneration = 0;
  int _metadataGeneration = 0;
  int _command = 0;
  int _playlistTicket = 0;
  Track? _upNext;
  AlbumQueueContinuation? _albumContinuation;
  int _trackStartedAtMs = 0;
  int _lastLocalProgressMs = 0;
  int _lastCloudProgressMs = 0;
  int _lastSessionSaveMs = 0;
  int _lastSessionUpdatedAtMs = 0;
  int _streamResolvedAtMs = 0;
  bool _sessionEstablished = false;
  String? _autoRecoveredTrackKey;
  bool _hasExplicitSessionSnapshot = false;
  static const int _kStaleStreamRefreshMs = 12 * 60 * 1000;
  Timer? _persistVolume;
  Timer? _sleepTickTimer;
  int? _sleepDeadlineEpochMs;
  double? _unsavedVolume;
  int get transportRevision => _command;
  PlaybackRepeatMode _beforeShuffle = PlaybackRepeatMode.loopAll;

  @override
  PlaybackState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final savedVolume = (prefs.getDouble(_kVolumeKey) ?? 0.85).clamp(0.0, 1.0);
    final savedRepeatMode = PlaybackRepeatMode.fromName(
      prefs.getString(_kRepeatModeKey),
    );
    if (savedRepeatMode != PlaybackRepeatMode.shuffle) {
      _beforeShuffle = savedRepeatMode;
    }
    var liked = _decodeTrackList(prefs.getString(_kLikedKey));
    var recent = _decodeTrackList(prefs.getString(_kRecentKey));
    final recentTs = _decodeTimestampMap(prefs.getString(_kRecentTsKey));

    if (prefs.getBool(_kLegacyEpisodesMigratedKey) != true) {
      final migrated = _migrateLegacySpokenEpisodes(prefs, liked, recent);
      liked = migrated.liked;
      recent = migrated.recent;
    }

    final savedSession = _decodeSessionSnapshot(
      prefs.getString(_kLastSessionKey),
    );
    _hasExplicitSessionSnapshot = savedSession != null;
    _lastSessionUpdatedAtMs = savedSession?.updatedAtMs ?? 0;

    Track? initialTrack = savedSession?.track ?? recent.firstOrNull;
    List<Track> initialQueue = recent;
    int initialIndex = recent.isEmpty ? -1 : 0;
    if (initialTrack != null) {
      final found = recent.indexOf(initialTrack);
      if (found >= 0) {
        initialIndex = found;
      } else {
        initialQueue = List<Track>.unmodifiable([initialTrack, ...recent]);
        initialIndex = 0;
      }
    }

    Duration initialDuration = initialTrack?.duration ?? Duration.zero;
    if (savedSession != null &&
        savedSession.durationMs > initialDuration.inMilliseconds) {
      initialDuration = Duration(milliseconds: savedSession.durationMs);
    }

    Duration initialPosition = Duration.zero;
    if (savedSession != null && savedSession.track == initialTrack) {
      final maxMs = initialDuration.inMilliseconds;
      final posMs = savedSession.positionMs;
      if (posMs >= 1000 && (maxMs <= 0 || posMs < maxMs - 3000)) {
        initialPosition = Duration(milliseconds: posMs);
      }
    } else if (initialTrack != null &&
        initialTrack.platform == MusicPlatformId.ximalaya) {
      initialPosition = ref
          .read(listeningProgressProvider.notifier)
          .resumeOffsetFor(initialTrack);
    }

    final initialRate = initialTrack?.platform == MusicPlatformId.ximalaya
        ? (prefs.getDouble('flow_spoken_playback_rate') ?? 1.0).clamp(0.5, 3.0)
        : 1.0;
    timeline = PlaybackTimeline()
      ..reset(initialDuration, position: initialPosition)
      ..setRate(initialRate);
    ref.onDispose(() {
      _loadGeneration++;
      _metadataGeneration++;
      _command++;
      _session?.dispose();
      _session = null;
      _persistVolume?.cancel();
      _sleepTickTimer?.cancel();
      _saveVolume(prefs);
      timeline.dispose();
    });
    if (initialTrack != null) {
      unawaited(_syncCoverHue(initialTrack));
      Future.microtask(() {
        if (!ref.mounted || state.currentTrack != initialTrack) return;
        unawaited(
          _loadText(
            initialTrack,
            _metadataGeneration,
            ref.read(appSettingsProvider).preferAmllTtml,
          ),
        );
      });
    }

    return PlaybackState(
      volume: savedVolume,
      playbackRate: initialRate,
      repeatMode: savedRepeatMode,
      likedTracks: liked,
      recentTracks: recent,
      localPlayTimestamps: recentTs,
      currentTrack: initialTrack,
      queue: initialQueue,
      currentIndex: initialIndex,
      position: initialPosition,
      duration: initialDuration,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  MusicProvider _providerFor(MusicPlatformId platform) =>
      ref.read(musicProviderByIdProvider(platform));

  ({List<Track> liked, List<Track> recent}) _migrateLegacySpokenEpisodes(
    SharedPreferences prefs,
    List<Track> currentLiked,
    List<Track> currentRecent,
  ) {
    final rows = prefs.getStringList(_kLegacySpokenShelfKey) ?? const [];
    if (rows.isEmpty) {
      unawaited(prefs.setBool(_kLegacyEpisodesMigratedKey, true));
      return (liked: currentLiked, recent: currentRecent);
    }
    final nextLiked = [...currentLiked];
    final nextRecent = [...currentRecent];
    var changedLiked = false;
    var changedRecent = false;
    for (final row in rows) {
      try {
        final data = jsonDecode(row) as Map<String, dynamic>;
        if (data['type'] != 'episode') continue;
        final id = (data['id'] as num?)?.toInt() ?? 0;
        final title = (data['title'] ?? '').toString().trim();
        if (id <= 0 || title.isEmpty) continue;
        final track = Track(
          id: id,
          name: title,
          artists: const [ArtistRef(id: 0, name: '喜马拉雅')],
          album: const AlbumRef(
            id: 0,
            name: '喜马拉雅有声',
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: 0,
          platform: MusicPlatformId.ximalaya,
        );
        if (data['saved'] == true && !nextLiked.contains(track)) {
          nextLiked.add(track);
          changedLiked = true;
        }
        if (!nextRecent.contains(track)) {
          nextRecent.add(track);
          changedRecent = true;
        }
      } on Object {
        // Ignore malformed legacy entry.
      }
    }
    unawaited(() async {
      try {
        if (changedLiked) await _saveTrackList(_kLikedKey, nextLiked);
        if (changedRecent) await _saveTrackList(_kRecentKey, nextRecent);
        await prefs.setBool(_kLegacyEpisodesMigratedKey, true);
      } on Object {
        // Best-effort legacy migration write.
      }
    }());
    return (
      liked: List<Track>.unmodifiable(nextLiked),
      recent: List<Track>.unmodifiable(nextRecent),
    );
  }

  void _flushCurrentProgress({
    bool syncCloud = false,
    bool completed = false,
  }) {
    final track = state.currentTrack;
    if (track == null) return;
    final pos = timeline.position;
    final dur = state.duration > Duration.zero
        ? state.duration
        : track.duration;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _saveLastSessionSnapshot(
      track,
      position: completed ? Duration.zero : pos,
      duration: dur,
      nowMs: nowMs,
    );
    if (track.platform != MusicPlatformId.ximalaya) return;
    final playedSec = _trackStartedAtMs > 0
        ? max(1, (nowMs - _trackStartedAtMs) ~/ 1000)
        : pos.inSeconds;
    ref
        .read(listeningProgressProvider.notifier)
        .recordProgress(
          track,
          position: pos,
          duration: dur,
          completed: completed,
          immediateSave: true,
          syncCloud: syncCloud,
          startedAtMs: _trackStartedAtMs,
          playedSeconds: playedSec,
        );
    _lastLocalProgressMs = nowMs;
    if (syncCloud) _lastCloudProgressMs = nowMs;
  }

  bool _current(int token) => ref.mounted && token == _loadGeneration;

  int interpolatedPositionMs() => timeline.position.inMilliseconds;

  PlaybackSession _newSession(int token) => PlaybackSession(
    output: ref.read(playbackOutputFactoryProvider)(),
    pollInterval: PlaybackTimeline.pollInterval,
    onSample: (position) {
      if (!_current(token)) return;
      _sessionEstablished = true;
      timeline.sample(position);
      final total = state.duration;
      final next = total > Duration.zero && position > total ? total : position;
      if (state.position != next) state = state.copyWith(position: next);
      final track = state.currentTrack;
      if (track != null && state.isPlaying) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - _lastSessionSaveMs >= 5000) {
          _saveLastSessionSnapshot(
            track,
            position: next,
            duration: total > Duration.zero ? total : track.duration,
            nowMs: nowMs,
          );
        }
        if (track.platform == MusicPlatformId.ximalaya &&
            nowMs - _lastLocalProgressMs >= 5000) {
          final shouldSyncCloud = nowMs - _lastCloudProgressMs >= 25000;
          _lastLocalProgressMs = nowMs;
          if (shouldSyncCloud) _lastCloudProgressMs = nowMs;
          final playedSec = _trackStartedAtMs > 0
              ? max(1, (nowMs - _trackStartedAtMs) ~/ 1000)
              : next.inSeconds;
          ref
              .read(listeningProgressProvider.notifier)
              .recordProgress(
                track,
                position: next,
                duration: total > Duration.zero ? total : track.duration,
                syncCloud: shouldSyncCloud,
                startedAtMs: _trackStartedAtMs,
                playedSeconds: playedSec,
              );
        }
      }
    },
    onDuration: (duration) {
      if (!_current(token) || duration == state.duration) return;
      _sessionEstablished = true;
      timeline.setDuration(duration);
      state = state.copyWith(duration: duration, position: timeline.position);
    },
    onPlaying: (playing) {
      if (!_current(token)) return;
      if (playing) _sessionEstablished = true;
      timeline.setPlaying(playing);
      if (state.isPlaying != playing ||
          state.playWhenReady != playing ||
          state.isLoading) {
        state = state.copyWith(
          isPlaying: playing,
          playWhenReady: playing,
          isLoading: false,
          position: timeline.position,
        );
      }
    },
    onCompleted: () {
      if (_current(token)) _handleTrackCompleted();
    },
    onError: (error) {
      if (!_current(token)) return;
      final track = state.currentTrack;
      final key = track == null ? null : '${track.platform.id}:${track.id}';
      if (_sessionEstablished &&
          state.playWhenReady &&
          track != null &&
          state.currentIndex >= 0 &&
          _autoRecoveredTrackKey != key) {
        _autoRecoveredTrackKey = key;
        unawaited(
          _loadAndPlayIndex(
            state.currentIndex,
            startAt: timeline.position,
            useSavedResume: false,
            playWhenReady: true,
            preserveTrack: true,
            isAutoRecovery: true,
          ),
        );
        return;
      }
      _loadFailed(token, '播放失败：$error');
    },
  );

  void _loadFailed(
    int token,
    String error, {
    bool requiresXimalayaLogin = false,
  }) {
    if (!_current(token)) return;
    _session?.dispose();
    _session = null;
    timeline.setPlaying(false);
    state = state.copyWith(
      isLoading: false,
      isPlaying: false,
      playWhenReady: false,
      clearStreamInfo: true,
      errorMessage: error,
      requiresXimalayaLogin: requiresXimalayaLogin,
    );
  }

  /// A slow playlist must not replace a newer queue or undo a pause/seek.
  /// Keep the current recording running until the new list is ready.
  Future<String?> playPlaylist(
    int id, {
    MusicPlatformId platform = MusicPlatformId.netease,
  }) async {
    final ticket = ++_playlistTicket;
    final command = _command;
    bool current() =>
        ref.mounted && ticket == _playlistTicket && command == _command;
    try {
      final detail = await _providerFor(platform).fetchPlaylistDetail(id);
      if (!current()) return null;
      if (detail.tracks.isEmpty) {
        return platform == MusicPlatformId.ximalaya
            ? '这个专辑暂无可收听的分集'
            : '这个歌单暂无可播放的歌曲';
      }
      int startIndex = 0;
      Duration? startOffset;
      if (platform == MusicPlatformId.ximalaya) {
        final resume = ref.read(listeningProgressProvider).albumOf(id);
        final targetTrackId = resume?.trackId ?? detail.lastPlayTrackId;
        if (targetTrackId != null) {
          final found = detail.tracks.indexWhere((t) => t.id == targetTrackId);
          if (found >= 0) {
            startIndex = found;
            startOffset = ref
                .read(listeningProgressProvider.notifier)
                .resumeOffsetFor(detail.tracks[found]);
          }
        }
      }
      await playQueue(
        detail.tracks,
        initialIndex: startIndex,
        initialPosition: startOffset,
        albumContinuation:
            platform == MusicPlatformId.ximalaya && detail.hasMorePages
            ? (
                albumId: detail.id,
                totalCount: detail.effectiveTotalCount,
                nextPage: detail.pageNum + 1,
                pageSize: detail.pageSize,
                ascending: detail.ascending,
              )
            : null,
      );
    } catch (_) {
      if (current()) {
        return platform == MusicPlatformId.ximalaya
            ? '专辑加载失败，请稍后重试'
            : '歌单加载失败，请稍后重试';
      }
    }
    return null;
  }

  Future<void> selectTrack(
    List<Track> tracks,
    int index, {
    AlbumQueueContinuation? albumContinuation,
  }) {
    if (index < 0 || index >= tracks.length) return Future.value();
    if (state.currentIndex == index &&
        (state.isLoading || state.streamInfo != null) &&
        listEquals(state.queue, tracks)) {
      return togglePlayPause();
    }
    return playQueue(
      tracks,
      initialIndex: index,
      albumContinuation: albumContinuation,
    );
  }

  Future<void> playQueue(
    List<Track> tracks, {
    int initialIndex = 0,
    bool shuffle = false,
    Duration? initialPosition,
    AlbumQueueContinuation? albumContinuation,
  }) async {
    if (tracks.isEmpty) return;
    final safeIdx = initialIndex.clamp(0, tracks.length - 1);
    _albumContinuation = albumContinuation;
    if (shuffle && state.repeatMode != PlaybackRepeatMode.shuffle) {
      toggleShuffle();
    }
    await _loadAndPlayIndex(
      safeIdx,
      queue: List<Track>.unmodifiable(tracks),
      startAt: initialPosition ?? Duration.zero,
      useSavedResume: initialPosition == null,
    );
  }

  /// Resumes a Ximalaya spoken episode immediately at [initialPosition] and
  /// asynchronously hydrates its parent album episode queue + pagination
  /// continuation so the queue panel displays the full album and auto-advances.
  Future<void> resumeSpokenEpisode(
    Track track, {
    Duration? initialPosition,
    int? albumId,
  }) async {
    final effectiveAlbumId = (albumId != null && albumId > 0)
        ? albumId
        : track.album.id;
    // If already queued inside the exact album queue, jump smoothly in place!
    if (effectiveAlbumId > 0 &&
        _isSameAlbumQueue(state.queue, effectiveAlbumId)) {
      final idx = state.queue.indexWhere((t) => t.id == track.id);
      if (idx >= 0) {
        await _loadAndPlayIndex(
          idx,
          startAt: initialPosition ?? Duration.zero,
          useSavedResume: initialPosition == null,
        );
        return;
      }
    }
    _albumContinuation = null;
    await _loadAndPlayIndex(
      0,
      queue: List<Track>.unmodifiable([track]),
      startAt: initialPosition ?? Duration.zero,
      useSavedResume: initialPosition == null,
      hydrateAlbumId:
          track.platform == MusicPlatformId.ximalaya && effectiveAlbumId > 0
          ? effectiveAlbumId
          : null,
    );
  }

  static bool _isSameAlbumQueue(List<Track> queue, int albumId) =>
      queue.length > 1 &&
      albumId > 0 &&
      queue.every(
        (t) =>
            t.platform == MusicPlatformId.ximalaya && t.album.id == albumId,
      );

  static int? _parseOrderHintFromTitle(String title) {
    final m = _titleOrderPattern.firstMatch(title);
    if (m == null) return null;
    final parsed = int.tryParse(m.group(1)!);
    return (parsed != null && parsed > 0) ? parsed : null;
  }

  Future<void> _hydrateSpokenAlbumQueue(
    Track track, {
    required int albumId,
    required int token,
  }) async {
    if (albumId <= 0 || track.platform != MusicPlatformId.ximalaya) return;
    const pageSize = 30;
    try {
      final provider = _providerFor(MusicPlatformId.ximalaya);
      final savedAlbum = ref.read(listeningProgressProvider).albumOf(albumId);
      final hintedOrder =
          track.orderNo ??
          (savedAlbum != null && savedAlbum.trackId == track.id
              ? savedAlbum.orderNo
              : null) ??
          _parseOrderHintFromTitle(track.name);
      final initialPage = (hintedOrder != null && hintedOrder > 0)
          ? (((hintedOrder - 1) ~/ pageSize) + 1)
          : 1;

      var matchedPage = await provider.fetchAlbumPage(
        albumId,
        page: initialPage,
        pageSize: pageSize,
        ascending: true,
      );
      if (!_current(token)) return;
      var foundIdx = matchedPage.tracks.indexWhere((t) => t.id == track.id);

      // If not found on hinted page, fall back to page 1 and scan first few pages.
      if (foundIdx < 0 && initialPage != 1) {
        final page1 = await provider.fetchAlbumPage(
          albumId,
          page: 1,
          pageSize: pageSize,
          ascending: true,
        );
        if (!_current(token)) return;
        final idx1 = page1.tracks.indexWhere((t) => t.id == track.id);
        if (idx1 >= 0) {
          matchedPage = page1;
          foundIdx = idx1;
        } else if (matchedPage.tracks.isEmpty && page1.tracks.isNotEmpty) {
          matchedPage = page1;
        }
      }

      if (foundIdx < 0 && matchedPage.effectiveTotalCount > pageSize) {
        final totalPages = (matchedPage.effectiveTotalCount / pageSize).ceil();
        final maxProbe = min(totalPages, 5);
        for (var p = 2; p <= maxProbe; p++) {
          if (p == initialPage) continue;
          final probe = await provider.fetchAlbumPage(
            albumId,
            page: p,
            pageSize: pageSize,
            ascending: true,
          );
          if (!_current(token)) return;
          final idx = probe.tracks.indexWhere((t) => t.id == track.id);
          if (idx >= 0) {
            matchedPage = probe;
            foundIdx = idx;
            break;
          }
        }
      }

      if (!_current(token) || matchedPage.tracks.isEmpty) return;

      final totalCount = matchedPage.effectiveTotalCount;
      final totalPages = max(1, (totalCount / pageSize).ceil());
      var nextPage = matchedPage.pageNum + 1;

      if (foundIdx >= 0) {
        var tracks = [...matchedPage.tracks];
        // If resuming on the final episode of this page, preload the next page
        // immediately so the Queue panel shows upcoming chapters & auto-advances.
        if (foundIdx == tracks.length - 1 && nextPage <= totalPages) {
          try {
            final more = await provider.fetchAlbumPage(
              albumId,
              page: nextPage,
              pageSize: pageSize,
              ascending: true,
            );
            if (!_current(token)) return;
            final seen = {for (final t in tracks) t.id};
            for (final t in more.tracks) {
              if (seen.add(t.id)) tracks.add(t);
            }
            nextPage++;
          } catch (_) {}
        }

        final canonical = tracks[foundIdx];
        final current = state.currentTrack ?? track;
        final mergedTrack = Track(
          id: canonical.id,
          name: canonical.name.isNotEmpty ? canonical.name : current.name,
          artists: canonical.artists.isNotEmpty
              ? canonical.artists
              : current.artists,
          album: AlbumRef(
            id: albumId,
            name: canonical.album.name.isNotEmpty
                ? canonical.album.name
                : (matchedPage.title.isNotEmpty
                      ? matchedPage.title
                      : current.album.name),
            coverUrl:
                canonical.album.coverUrl ??
                matchedPage.coverUrl ??
                current.album.coverUrl,
            artistName: canonical.album.artistName ?? current.album.artistName,
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: current.durationMs > 0
              ? current.durationMs
              : canonical.durationMs,
          platform: MusicPlatformId.ximalaya,
          orderNo: canonical.orderNo ?? current.orderNo,
          isPaid: canonical.isPaid,
          isFree: canonical.isFree,
          isVipFree: canonical.isVipFree,
          isAuthorized: canonical.isAuthorized,
          intro: current.intro ?? canonical.intro,
          albumIntro: canonical.albumIntro ?? current.albumIntro,
          breakSecond: current.breakSecond ?? canonical.breakSecond,
          playCount: max(canonical.playCount, current.playCount),
          publishedAt: canonical.publishedAt ?? current.publishedAt,
          headSkipSec: current.headSkipSec ?? canonical.headSkipSec,
          tailSkipSec: current.tailSkipSec ?? canonical.tailSkipSec,
        );
        tracks[foundIdx] = mergedTrack;
        _albumContinuation = nextPage <= totalPages
            ? (
                albumId: albumId,
                totalCount: totalCount,
                nextPage: nextPage,
                pageSize: pageSize,
                ascending: true,
              )
            : null;
        state = state.copyWith(
          currentTrack: mergedTrack,
          queue: List<Track>.unmodifiable(tracks),
          currentIndex: foundIdx,
        );
      } else {
        // Episode lies outside probed pages: still attach real album metadata,
        // album episodes, and continuation so playback never dead-ends at 1 track.
        final current = state.currentTrack ?? track;
        final enriched = Track(
          id: current.id,
          name: current.name,
          artists: current.artists,
          album: AlbumRef(
            id: albumId,
            name: matchedPage.title.isNotEmpty
                ? matchedPage.title
                : current.album.name,
            coverUrl: matchedPage.coverUrl ?? current.album.coverUrl,
            artistName: current.album.artistName,
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: current.durationMs,
          platform: MusicPlatformId.ximalaya,
          orderNo: current.orderNo,
          isPaid: current.isPaid,
          isFree: current.isFree,
          isVipFree: current.isVipFree,
          isAuthorized: current.isAuthorized,
          intro: current.intro,
          albumIntro: matchedPage.description ?? current.albumIntro,
          breakSecond: current.breakSecond,
        );
        final combined = <Track>[
          enriched,
          for (final t in matchedPage.tracks)
            if (t.id != enriched.id) t,
        ];
        _albumContinuation = nextPage <= totalPages
            ? (
                albumId: albumId,
                totalCount: totalCount,
                nextPage: nextPage,
                pageSize: pageSize,
                ascending: true,
              )
            : null;
        state = state.copyWith(
          currentTrack: enriched,
          queue: List<Track>.unmodifiable(combined),
          currentIndex: 0,
        );
      }
    } catch (_) {
      // Best-effort hydration; active audio playback continues undisturbed.
    }
  }

  Future<void> playSingleTrack(Track track) async {
    if (track.platform == MusicPlatformId.ximalaya && track.album.id > 0) {
      await resumeSpokenEpisode(track);
      return;
    }
    final existingIdx = state.queue.indexOf(track);
    if (existingIdx >= 0) {
      await _loadAndPlayIndex(existingIdx);
      return;
    }
    _albumContinuation = null;
    final nextQueue = <Track>[track, ...state.queue];
    await _loadAndPlayIndex(0, queue: List<Track>.unmodifiable(nextQueue));
  }

  Future<void> jumpToIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _loadAndPlayIndex(index);
  }

  Future<void> _loadAndPlayIndex(
    int index, {
    List<Track>? queue,
    AudioQualityLevel? overrideQuality,
    Duration startAt = Duration.zero,
    bool useSavedResume = true,
    bool playWhenReady = true,
    bool preserveTrack = false,
    int? hydrateAlbumId,
    bool isAutoRecovery = false,
  }) async {
    final tracks = queue ?? state.queue;
    if (index < 0 || index >= tracks.length) return;
    if (!preserveTrack) {
      _flushCurrentProgress(syncCloud: true);
    }
    final track = tracks[index];
    final token = ++_loadGeneration;
    _command++;
    _session?.dispose();
    _session = null;
    _sessionEstablished = false;
    if (!isAutoRecovery) {
      _autoRecoveredTrackKey = null;
    }
    final effectiveRate = track.platform == MusicPlatformId.ximalaya
        ? ref.read(appSettingsProvider).spokenPlaybackRate
        : 1.0;

    if (preserveTrack) {
      // A quality change is still the same recording. Keep the queue,
      // palette, lyric scroll position, and playhead through preparation.
      timeline.setPlaying(false);
      timeline.setRate(effectiveRate);
      timeline.seek(startAt);
      state = state.copyWith(
        isLoading: true,
        playWhenReady: playWhenReady,
        playbackRate: effectiveRate,
        position: startAt,
        clearError: true,
      );
    } else {
      if (queue != null || _upNext == track) _upNext = null;
      final resolvedStart =
          (startAt == Duration.zero &&
              useSavedResume &&
              track.platform == MusicPlatformId.ximalaya)
          ? ref.read(listeningProgressProvider.notifier).resumeOffsetFor(track)
          : startAt;
      _trackStartedAtMs = DateTime.now().millisecondsSinceEpoch;
      _lastLocalProgressMs = _trackStartedAtMs;
      _lastCloudProgressMs = _trackStartedAtMs;
      timeline.reset(track.duration, position: resolvedStart);
      timeline.setRate(effectiveRate);
      state = state.copyWith(
        currentTrack: track,
        queue: tracks,
        currentIndex: index,
        playWhenReady: playWhenReady,
        isLoading: true,
        isPlaying: false,
        playbackRate: effectiveRate,
        position: timeline.position,
        duration: track.duration,
        clearStreamInfo: true,
        clearError: true,
        lyrics: ParsedLyrics.empty,
        isLoadingLyrics: true,
        comments: const [],
        isLoadingComments: true,
      );
      _recordRecentPlay(track);
      _saveLastSessionSnapshot(
        track,
        position: resolvedStart,
        duration: track.duration,
        nowMs: _trackStartedAtMs,
      );
      unawaited(_syncCoverHue(track));
      unawaited(
        _loadLyricsAndComments(
          track,
          ++_metadataGeneration,
          ref.read(appSettingsProvider).preferAmllTtml,
        ),
      );
      if (hydrateAlbumId != null && hydrateAlbumId > 0) {
        unawaited(
          _hydrateSpokenAlbumQueue(
            track,
            albumId: hydrateAlbumId,
            token: token,
          ),
        );
      }
    }

    try {
      final quality =
          overrideQuality ?? ref.read(appSettingsProvider).preferredQuality;
      final provider = _providerFor(track.platform);
      final stream = await provider.resolveStream(
        track,
        preferredQuality: quality,
      );
      if (!_current(token)) return;
      if (stream != null && stream.isLocked) {
        final needsLogin =
            track.platform == MusicPlatformId.ximalaya &&
            !ref.read(ximalayaClientProvider).hasLoginCookie;
        final msg =
            stream.lockReason ??
            (needsLogin
                ? '该分集需登录喜马拉雅账号后收听'
                : '该分集需喜马拉雅 VIP 或已购权限');
        _loadFailed(token, msg, requiresXimalayaLogin: needsLogin);
        showFlowBanner(msg, level: BannerLevel.warning);
        return;
      }
      if (stream == null || stream.url.isEmpty) {
        final msg = track.platform == MusicPlatformId.ximalaya
            ? '该节目暂无可用音源（可能需要登录喜马拉雅 VIP 或已购账号）'
            : '该曲目暂无可用音源（可能需要登录网易云 VIP 账号）';
        _loadFailed(
          token,
          msg,
          requiresXimalayaLogin:
              track.platform == MusicPlatformId.ximalaya &&
              !ref.read(ximalayaClientProvider).hasLoginCookie,
        );
        return;
      }
      _streamResolvedAtMs = DateTime.now().millisecondsSinceEpoch;
      state = state.copyWith(streamInfo: stream);
      if (ref.read(audioEngineEnabledProvider)) {
        final session = _session = _newSession(token);
        await session.open(
          stream.url,
          state.volume,
          position: timeline.position,
          playing: state.playWhenReady,
          rate: effectiveRate,
        );
      } else {
        timeline.setPlaying(state.playWhenReady);
        state = state.copyWith(
          isLoading: false,
          isPlaying: state.playWhenReady,
        );
      }
    } catch (e) {
      _loadFailed(token, '播放失败：$e');
    }
  }

  Future<void> switchQuality(AudioQualityLevel newQuality) async {
    final token = _loadGeneration;
    await ref
        .read(appSettingsProvider.notifier)
        .setPreferredQuality(newQuality);
    if (!_current(token) ||
        !state.hasTrack ||
        state.currentIndex < 0 ||
        ref.read(appSettingsProvider).preferredQuality != newQuality) {
      return;
    }
    if (state.streamInfo?.quality == newQuality && !state.isLoading) return;
    await _loadAndPlayIndex(
      state.currentIndex,
      overrideQuality: newQuality,
      startAt: timeline.position,
      playWhenReady: state.playWhenReady,
      preserveTrack: state.streamInfo != null || state.isLoading,
    );
  }

  /// Reload text metadata without starting another stream or resetting time.
  Future<bool> refreshMetadata() async {
    final track = state.currentTrack;
    if (track == null) return false;
    final token = ++_metadataGeneration;
    final result = await Future.wait([
      _loadText(track, token, ref.read(appSettingsProvider).preferAmllTtml),
      _loadComments(track, token),
    ]);
    return ref.mounted &&
        token == _metadataGeneration &&
        result.every((s) => s);
  }

  Future<void> _loadLyricsAndComments(
    Track track,
    int token,
    bool preferAmll,
  ) async {
    await Future.wait([
      _loadText(track, token, preferAmll),
      _loadComments(track, token),
    ]);
  }

  Future<bool> _loadText(Track track, int token, bool preferAmll) async {
    try {
      final lyrics = await _providerFor(track.platform).fetchLyrics(
        track,
        preferAmllTtml: preferAmll,
      );
      if (ref.mounted && token == _metadataGeneration) {
        state = state.copyWith(lyrics: lyrics, isLoadingLyrics: false);
        return true;
      }
    } catch (_) {
      if (ref.mounted && token == _metadataGeneration) {
        state = state.copyWith(isLoadingLyrics: false);
      }
    }
    return false;
  }

  Future<bool> _loadComments(Track track, int token) async {
    try {
      final comments = await _providerFor(
        track.platform,
      ).fetchHotComments(track.id, limit: 25);
      if (ref.mounted && token == _metadataGeneration) {
        state = state.copyWith(comments: comments, isLoadingComments: false);
        return true;
      }
    } catch (_) {
      if (ref.mounted && token == _metadataGeneration) {
        state = state.copyWith(isLoadingComments: false);
      }
    }
    return false;
  }

  Future<void> togglePlayPause() => _setPlaying(!state.playWhenReady);
  Future<void> play() => _setPlaying(true);
  Future<void> pause() => _setPlaying(false);

  Future<void> seekRelative(Duration delta) => seek(timeline.position + delta);

  Future<void> setPlaybackRate(double rate) async {
    final clamped = rate.clamp(0.5, 3.0);
    await ref.read(appSettingsProvider.notifier).setSpokenPlaybackRate(clamped);
    if (!ref.mounted) return;
    if (state.currentTrack?.platform != MusicPlatformId.ximalaya) return;
    if ((state.playbackRate - clamped).abs() < 0.001) return;
    timeline.setRate(clamped);
    state = state.copyWith(
      playbackRate: clamped,
      position: timeline.position,
    );
    final session = _session;
    if (session != null) {
      try {
        await session.setPlaybackRate(clamped);
      } catch (error) {
        if (ref.mounted && session == _session) {
          state = state.copyWith(errorMessage: '调整倍速失败：$error');
        }
      }
    }
  }

  // System media keys may repeat. Never interpret "pause" as a toggle,
  // even during a slow URL resolution or an in-flight decoder command.
  Future<void> _setPlaying(bool requested) async {
    _playlistTicket++;
    if (!state.hasTrack || state.playWhenReady == requested) return;
    if (!requested) {
      _flushCurrentProgress(syncCloud: true);
    }
    if (state.streamInfo == null && !state.isLoading) {
      if (!requested) return;
      final idx = state.currentIndex >= 0 ? state.currentIndex : 0;
      final current = state.currentTrack;
      final shouldHydrateAlbum =
          current != null &&
          current.platform == MusicPlatformId.ximalaya &&
          current.album.id > 0 &&
          _albumContinuation == null &&
          !_isSameAlbumQueue(state.queue, current.album.id);
      await _loadAndPlayIndex(
        idx,
        startAt: timeline.position,
        useSavedResume: timeline.position == Duration.zero,
        hydrateAlbumId: shouldHydrateAlbum ? current.album.id : null,
      );
      return;
    }
    if (requested &&
        !state.isPlaying &&
        !state.isLoading &&
        state.streamInfo != null &&
        _streamResolvedAtMs > 0 &&
        state.currentIndex >= 0 &&
        DateTime.now().millisecondsSinceEpoch - _streamResolvedAtMs >=
            _kStaleStreamRefreshMs) {
      await _loadAndPlayIndex(
        state.currentIndex,
        startAt: timeline.position,
        useSavedResume: false,
        playWhenReady: true,
        preserveTrack: true,
      );
      return;
    }
    final command = ++_command;
    final session = _session;
    if (session == null && !state.isLoading) {
      timeline.setPlaying(requested);
      state = state.copyWith(
        isPlaying: requested,
        playWhenReady: requested,
        position: timeline.position,
      );
      return;
    }
    state = state.copyWith(playWhenReady: requested);
    try {
      await session?.setPlaying(requested);
    } catch (e) {
      if (ref.mounted && command == _command) {
        _loadFailed(_loadGeneration, '播放失败：$e');
      }
    }
  }

  /// Equips [track] (and optional [queue]) into the transport without starting
  /// audible playback, used by Android MediaSession `onPrepareFromMediaId`.
  Future<void> prepareTrack(Track track, {List<Track>? queue}) async {
    final targetQueue = queue != null && queue.contains(track)
        ? List<Track>.unmodifiable(queue)
        : (state.queue.contains(track)
              ? state.queue
              : List<Track>.unmodifiable([track, ...state.queue]));
    final idx = targetQueue.indexOf(track);
    final shouldHydrate =
        track.platform == MusicPlatformId.ximalaya &&
        track.album.id > 0 &&
        !_isSameAlbumQueue(targetQueue, track.album.id);
    await _loadAndPlayIndex(
      idx < 0 ? 0 : idx,
      queue: targetQueue,
      playWhenReady: false,
      hydrateAlbumId: shouldHydrate ? track.album.id : null,
    );
  }

  /// Release native playback and invalidate pending loads. The next play
  /// resumes the same queue and head, including after a notification stop.
  void stop() {
    _flushCurrentProgress(syncCloud: true);
    _playlistTicket++;
    _loadGeneration++;
    _command++;
    _session?.dispose();
    _session = null;
    timeline.setPlaying(false);
    state = state.copyWith(
      isPlaying: false,
      playWhenReady: false,
      isLoading: false,
      position: timeline.position,
      clearStreamInfo: true,
    );
  }

  Future<void> seek(Duration target) async {
    if (!state.hasTrack) return;
    final previous = timeline.position;
    final clamped = Duration(
      microseconds: target.inMicroseconds.clamp(
        0,
        state.duration > Duration.zero
            ? state.duration.inMicroseconds
            : max(0, target.inMicroseconds),
      ),
    );
    final command = ++_command;
    final session = _session;
    if (session != null) timeline.setPlaying(false);
    timeline.seek(clamped);
    state = state.copyWith(position: clamped, clearError: session != null);
    _flushCurrentProgress(syncCloud: false);
    if (session == null) return;
    try {
      await session.seek(clamped);
    } catch (e) {
      if (!ref.mounted || command != _command) return;
      timeline.seek(previous);
      timeline.setPlaying(state.isPlaying);
      state = state.copyWith(position: previous, errorMessage: '调整播放进度失败：$e');
    }
  }

  void _saveVolume(SharedPreferences prefs) {
    final latest = _unsavedVolume;
    _unsavedVolume = null;
    if (latest != null) unawaited(prefs.setDouble(_kVolumeKey, latest));
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if (state.volume == clamped) return;
    state = state.copyWith(volume: clamped);
    _unsavedVolume = clamped;
    _persistVolume?.cancel();
    _persistVolume = Timer(
      const Duration(milliseconds: 240),
      () => _saveVolume(_prefs),
    );
    final session = _session;
    if (session == null) return;
    try {
      await session.setVolume(clamped);
    } catch (error) {
      if (ref.mounted && session == _session && state.volume == clamped) {
        state = state.copyWith(errorMessage: '调整音量失败：$error');
      }
    }
  }

  /// Edit the queue in place without resetting the decoder or its clock.
  /// Explicit next-song requests take priority over shuffle and repeat once.
  bool enqueue(Track track, {bool next = false}) {
    final current = state.currentTrack;
    if (track == current) return false;
    final items = [...state.queue];
    final at = items.indexOf(track);
    if (!next && at >= 0) return false;
    ++_playlistTicket;
    if (current == null || state.currentIndex < 0) {
      timeline.reset(track.duration);
      state = state.copyWith(
        currentTrack: track,
        queue: List<Track>.unmodifiable([track]),
        currentIndex: 0,
        isPlaying: false,
        playWhenReady: false,
        isLoading: false,
        position: Duration.zero,
        duration: track.duration,
        clearStreamInfo: true,
        clearError: true,
        lyrics: ParsedLyrics.empty,
        comments: const [],
        isLoadingLyrics: true,
        isLoadingComments: true,
      );
      unawaited(_syncCoverHue(track));
      unawaited(
        _loadLyricsAndComments(
          track,
          ++_metadataGeneration,
          ref.read(appSettingsProvider).preferAmllTtml,
        ),
      );
      return true;
    }
    var index = state.currentIndex;
    if (at >= 0) {
      items.removeAt(at);
      if (at < index) index--;
    }
    if (next) {
      items.insert(index + 1, track);
      _upNext = track;
    } else {
      items.add(track);
    }
    state = state.copyWith(
      queue: List.unmodifiable(items),
      currentIndex: index,
    );
    return true;
  }

  bool removeQueued(int index, Track expected) {
    if (index < 0 ||
        index >= state.queue.length ||
        index == state.currentIndex ||
        state.queue[index] != expected) {
      return false;
    }
    final items = [...state.queue]..removeAt(index);
    if (_upNext == expected) _upNext = null;
    ++_playlistTicket;
    state = state.copyWith(
      queue: List.unmodifiable(items),
      currentIndex: state.currentIndex - (index < state.currentIndex ? 1 : 0),
    );
    return true;
  }

  void setRepeatMode(PlaybackRepeatMode mode, {bool announce = false}) {
    if (mode != PlaybackRepeatMode.shuffle) _beforeShuffle = mode;
    if (state.repeatMode != mode) {
      state = state.copyWith(repeatMode: mode);
      unawaited(_prefs.setString(_kRepeatModeKey, mode.name));
    }
    if (announce) {
      showFlowBanner('已切换：${mode.label}');
    }
  }

  void cycleRepeatMode({bool includeShuffle = true, bool announce = true}) {
    final order = includeShuffle
        ? const [
            PlaybackRepeatMode.loopAll,
            PlaybackRepeatMode.repeatOne,
            PlaybackRepeatMode.sequential,
            PlaybackRepeatMode.shuffle,
          ]
        : const [
            PlaybackRepeatMode.loopAll,
            PlaybackRepeatMode.repeatOne,
            PlaybackRepeatMode.sequential,
          ];
    final idx = order.indexOf(state.repeatMode);
    final next = order[(idx + 1) % order.length];
    setRepeatMode(next, announce: announce);
  }

  void toggleShuffle() {
    final current = state.repeatMode;
    if (current != PlaybackRepeatMode.shuffle) _beforeShuffle = current;
    final next = current == PlaybackRepeatMode.shuffle
        ? _beforeShuffle
        : PlaybackRepeatMode.shuffle;
    state = state.copyWith(repeatMode: next);
    unawaited(_prefs.setString(_kRepeatModeKey, next.name));
  }

  void setSleepTimer({int? minutes, bool stopAfterCurrent = false}) {
    _sleepTickTimer?.cancel();
    _sleepTickTimer = null;
    _sleepDeadlineEpochMs = null;

    if (stopAfterCurrent) {
      state = state.copyWith(
        sleepStopAfterCurrent: true,
        clearSleepMinutes: true,
      );
      showFlowBanner(
        state.isSpokenTrack ? '已开启定时：播完本集后自动暂停' : '已开启定时：播完当前歌曲后自动暂停',
      );
      return;
    }

    if (minutes != null && minutes > 0) {
      _sleepDeadlineEpochMs =
          DateTime.now().millisecondsSinceEpoch + minutes * 60 * 1000;
      state = state.copyWith(
        sleepStopAfterCurrent: false,
        sleepRemainingMinutes: minutes,
      );
      _sleepTickTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _checkSleepDeadline(),
      );
      showFlowBanner('已开启睡眠定时：$minutes 分钟后自动暂停');
      return;
    }

    if (state.hasSleepTimer) {
      state = state.copyWith(
        sleepStopAfterCurrent: false,
        clearSleepMinutes: true,
      );
      showFlowBanner('已关闭睡眠定时');
    }
  }

  void _checkSleepDeadline() {
    if (!ref.mounted) return;
    final deadline = _sleepDeadlineEpochMs;
    if (deadline == null) {
      _sleepTickTimer?.cancel();
      _sleepTickTimer = null;
      return;
    }
    final remainingMs = deadline - DateTime.now().millisecondsSinceEpoch;
    if (remainingMs <= 0) {
      _sleepTickTimer?.cancel();
      _sleepTickTimer = null;
      _sleepDeadlineEpochMs = null;
      state = state.copyWith(
        sleepStopAfterCurrent: false,
        clearSleepMinutes: true,
      );
      if (state.isPlaying || state.playWhenReady) {
        unawaited(pause());
      }
      showFlowBanner('睡眠定时已到，已自动暂停播放');
      return;
    }
    final nextMins = max(1, (remainingMs / 60000).ceil());
    if (state.sleepRemainingMinutes != nextMins) {
      state = state.copyWith(sleepRemainingMinutes: nextMins);
    }
  }

  void toggleRepeatOne() {
    final next = state.repeatMode == PlaybackRepeatMode.repeatOne
        ? PlaybackRepeatMode.loopAll
        : PlaybackRepeatMode.repeatOne;
    _beforeShuffle = next;
    state = state.copyWith(repeatMode: next);
    unawaited(_prefs.setString(_kRepeatModeKey, next.name));
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    final chosen = _upNext;
    _upNext = null;
    final index = chosen == null ? -1 : state.queue.indexOf(chosen);
    if (index >= 0 && index != state.currentIndex) {
      await _loadAndPlayIndex(index);
      return;
    }

    // Automatically fetch the next page when reaching the end of a paginated Ximalaya album.
    final cont = _albumContinuation;
    final hasMoreAlbumPages =
        cont != null &&
        cont.nextPage <= max(1, (cont.totalCount / cont.pageSize).ceil());
    if (state.repeatMode != PlaybackRepeatMode.shuffle &&
        state.currentIndex + 1 >= state.queue.length &&
        hasMoreAlbumPages) {
      final command = _command;
      try {
        final nextDetail = await ref
            .read(ximalayaClientProvider)
            .fetchAlbumPage(
              cont.albumId,
              page: cont.nextPage,
              pageSize: cont.pageSize,
              ascending: cont.ascending,
            );
        if (!ref.mounted || command != _command) return;
        final existing = state.queue.toSet();
        final fresh = [
          for (final t in nextDetail.tracks)
            if (!existing.contains(t)) t,
        ];
        if (fresh.isNotEmpty) {
          final merged = List<Track>.unmodifiable([...state.queue, ...fresh]);
          final totalPages = max(
            1,
            (nextDetail.effectiveTotalCount / cont.pageSize).ceil(),
          );
          _albumContinuation = (cont.nextPage + 1) <= totalPages
              ? (
                  albumId: cont.albumId,
                  totalCount: nextDetail.effectiveTotalCount,
                  nextPage: cont.nextPage + 1,
                  pageSize: cont.pageSize,
                  ascending: cont.ascending,
                )
              : null;
          await _loadAndPlayIndex(state.currentIndex + 1, queue: merged);
          return;
        } else {
          _albumContinuation = null;
        }
      } catch (_) {
        // Fall through to standard wrap-around if page fetch fails.
      }
    }

    if (state.queue.length == 1) {
      await _loadAndPlayIndex(0, startAt: Duration.zero, useSavedResume: false);
      return;
    }
    int nextIndex;
    if (state.repeatMode == PlaybackRepeatMode.shuffle) {
      final rand = Random();
      do {
        nextIndex = rand.nextInt(state.queue.length);
      } while (nextIndex == state.currentIndex);
    } else {
      nextIndex = (state.currentIndex + 1) % state.queue.length;
    }
    await _loadAndPlayIndex(nextIndex);
  }

  Future<void> previous({bool restartIfPlayed = true}) async {
    if (state.queue.isEmpty) return;
    if (restartIfPlayed && timeline.position.inSeconds > 4) {
      await seek(Duration.zero);
      return;
    }
    final prevIndex =
        (state.currentIndex - 1 + state.queue.length) % state.queue.length;
    await _loadAndPlayIndex(prevIndex);
  }

  void _handleTrackCompleted() {
    final finishedTrack = state.currentTrack;
    final wasTrial = state.streamInfo?.isTrial == true;
    if (finishedTrack != null &&
        finishedTrack.platform == MusicPlatformId.ximalaya) {
      _flushCurrentProgress(syncCloud: true, completed: !wasTrial);
      if (wasTrial) {
        // Check if next episode is also a restricted paid episode without登录/授权
        final nextIdx = state.currentIndex + 1;
        if (nextIdx >= state.queue.length ||
            (state.queue[nextIdx].isPaid &&
                !state.queue[nextIdx].isFree &&
                !ref.read(ximalayaClientProvider).hasLoginCookie)) {
          final needsLogin = !ref.read(ximalayaClientProvider).hasLoginCookie;
          final msg = needsLogin
              ? '本集试听已结束，登录喜马拉雅 VIP 或已购账号收听完整内容'
              : '本集试听已结束，后续章节需喜马拉雅会员或购买权限';
          _session?.dispose();
          _session = null;
          timeline.setPlaying(false);
          state = state.copyWith(
            isPlaying: false,
            playWhenReady: false,
            errorMessage: msg,
            requiresXimalayaLogin: needsLogin,
          );
          showFlowBanner(msg, level: BannerLevel.warning);
          return;
        }
      }
    }

    if (state.sleepStopAfterCurrent) {
      _session?.dispose();
      _session = null;
      timeline.setPlaying(false);
      state = state.copyWith(
        isPlaying: false,
        playWhenReady: false,
        sleepStopAfterCurrent: false,
        clearSleepMinutes: true,
      );
      showFlowBanner(
        finishedTrack?.platform == MusicPlatformId.ximalaya
            ? '本集播放完毕，睡眠定时已暂停播放'
            : '当前歌曲播放完毕，睡眠定时已暂停播放',
      );
      return;
    }

    if (_upNext == null &&
        state.repeatMode == PlaybackRepeatMode.repeatOne &&
        state.currentIndex >= 0) {
      unawaited(
        _loadAndPlayIndex(
          state.currentIndex,
          startAt: Duration.zero,
          useSavedResume: false,
        ),
      );
      return;
    }

    final cont = _albumContinuation;
    final hasMoreAlbumPages =
        cont != null &&
        cont.nextPage <= max(1, (cont.totalCount / cont.pageSize).ceil());
    if (_upNext == null &&
        state.repeatMode == PlaybackRepeatMode.sequential &&
        state.currentIndex + 1 >= state.queue.length &&
        !hasMoreAlbumPages) {
      _session?.dispose();
      _session = null;
      timeline.setPlaying(false);
      state = state.copyWith(isPlaying: false, playWhenReady: false);
      showFlowBanner(
        finishedTrack?.platform == MusicPlatformId.ximalaya
            ? '专辑已全部播完'
            : '播放列表已全部播完',
      );
      return;
    }

    unawaited(next());
  }

  /// The bookmark store waits for pending writes, then reloads the shared
  /// preferences once. A newer like or play always wins over this read.
  Future<void> reloadLocalLibrary() async {
    final before = state;
    await ref.read(savedCollectionsProvider.notifier).reload();
    if (!ref.mounted) return;
    state = state.copyWith(
      likedTracks: identical(state.likedTracks, before.likedTracks)
          ? _decodeTrackList(_prefs.getString(_kLikedKey))
          : null,
      recentTracks: identical(state.recentTracks, before.recentTracks)
          ? _decodeTrackList(_prefs.getString(_kRecentKey))
          : null,
    );
  }

  Future<void> toggleLike(Track track) async {
    final exists = state.likedTracks.contains(track);
    final nextLiked = !exists;
    final updated = exists
        ? state.likedTracks.where((t) => t != track).toList()
        : <Track>[track, ...state.likedTracks];
    state = state.copyWith(likedTracks: List<Track>.unmodifiable(updated));
    await _saveTrackList(_kLikedKey, updated);
    if (track.platform == MusicPlatformId.netease &&
        ref.read(appSettingsProvider).isLoggedIn) {
      unawaited(
        ref
            .read(neteaseClientProvider)
            .setTrackLike(track.id, like: nextLiked),
      );
    }
  }

  /// Merges signed-in NetEase cloud red-heart tracks while keeping local likes.
  void mergeCloudLikedTracks(List<Track> cloudTracks) {
    if (cloudTracks.isEmpty) return;
    final seen = <Track>{...state.likedTracks};
    var added = false;
    final merged = <Track>[...state.likedTracks];
    for (final t in cloudTracks) {
      if (t.id > 0 && seen.add(t)) {
        merged.add(t);
        added = true;
      }
    }
    if (!added) return;
    state = state.copyWith(likedTracks: List<Track>.unmodifiable(merged));
    unawaited(_saveTrackList(_kLikedKey, merged));
  }

  /// Silently equips a newer cloud-synced track/episode + breakpoint into the
  /// idle bottom playback bar on startup without starting audible playback.
  void adoptCloudResumeCandidate(
    Track track, {
    required Duration position,
    required int updatedAtMs,
    List<Track> fallbackQueue = const [],
  }) {
    if (track.id <= 0) return;
    if (state.isPlaying || state.playWhenReady || state.isLoading) return;

    // If same track is already resting at 0:00 and cloud has a newer breakpoint,
    // upgrade its resume position in place.
    if (state.currentTrack == track) {
      if (position > Duration.zero && state.position == Duration.zero) {
        final dur = state.duration > Duration.zero
            ? state.duration
            : track.duration;
        timeline.reset(dur, position: position);
        state = state.copyWith(position: position, duration: dur);
      }
      return;
    }

    final shouldReplace =
        !state.hasTrack ||
        (!_hasExplicitSessionSnapshot && updatedAtMs > 0) ||
        (_lastSessionUpdatedAtMs > 0 && updatedAtMs > _lastSessionUpdatedAtMs);
    if (!shouldReplace) return;

    final rate = track.platform == MusicPlatformId.ximalaya
        ? ref.read(appSettingsProvider).spokenPlaybackRate
        : 1.0;
    final nextQueue = fallbackQueue.isNotEmpty && fallbackQueue.contains(track)
        ? List<Track>.unmodifiable(fallbackQueue)
        : List<Track>.unmodifiable([
            track,
            ...state.queue.where((t) => t != track),
          ]);
    final nextIdx = nextQueue.indexOf(track);
    if (updatedAtMs > _lastSessionUpdatedAtMs) {
      _lastSessionUpdatedAtMs = updatedAtMs;
    }
    timeline
      ..reset(track.duration, position: position)
      ..setRate(rate);
    state = state.copyWith(
      currentTrack: track,
      queue: nextQueue,
      currentIndex: nextIdx < 0 ? 0 : nextIdx,
      playbackRate: rate,
      position: position,
      duration: track.duration,
      clearStreamInfo: true,
      clearError: true,
    );
    unawaited(_syncCoverHue(track));
    unawaited(
      _loadText(
        track,
        ++_metadataGeneration,
        ref.read(appSettingsProvider).preferAmllTtml,
      ),
    );
  }

  void _recordRecentPlay(Track track) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final updated = <Track>[
      track,
      ...state.recentTracks.where((t) => t != track),
    ].take(160).toList();
    final nextTs = <String, int>{
      ...state.localPlayTimestamps,
      '${track.platform.id}:${track.id}': nowMs,
    };
    if (nextTs.length > 220) {
      final sorted = nextTs.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      nextTs
        ..clear()
        ..addEntries(sorted.take(180));
    }
    state = state.copyWith(
      recentTracks: List<Track>.unmodifiable(updated),
      localPlayTimestamps: Map<String, int>.unmodifiable(nextTs),
    );
    unawaited(_saveTrackList(_kRecentKey, updated));
    unawaited(_prefs.setString(_kRecentTsKey, jsonEncode(nextTs)));
  }

  void _saveLastSessionSnapshot(
    Track track, {
    required Duration position,
    required Duration duration,
    required int nowMs,
  }) {
    _lastSessionSaveMs = nowMs;
    _lastSessionUpdatedAtMs = nowMs;
    _hasExplicitSessionSnapshot = true;
    final payload = jsonEncode({
      'track': track.toJson(),
      'cover512': track.resizedCover(512),
      'positionMs': max(0, position.inMilliseconds),
      'durationMs': max(0, duration.inMilliseconds),
      'updatedAtMs': nowMs,
    });
    unawaited(_prefs.setString(_kLastSessionKey, payload));
  }

  static ({Track track, int positionMs, int durationMs, int updatedAtMs})?
  _decodeSessionSnapshot(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return null;
    try {
      final map = jsonDecode(rawJson);
      if (map is! Map<String, dynamic>) return null;
      final trackRaw = map['track'];
      if (trackRaw is! Map<String, dynamic>) return null;
      final track = Track.fromNeteaseJson(trackRaw);
      if (track.id <= 0) return null;
      return (
        track: track,
        positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (map['durationMs'] as num?)?.toInt() ?? track.durationMs,
        updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
      );
    } on Object {
      return null;
    }
  }

  static Map<String, int> _decodeTimestampMap(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return const {};
    try {
      final map = jsonDecode(rawJson);
      if (map is! Map<String, dynamic>) return const {};
      final out = <String, int>{};
      for (final entry in map.entries) {
        final v = (entry.value as num?)?.toInt() ?? 0;
        if (v > 0) out[entry.key] = v;
      }
      return Map.unmodifiable(out);
    } on Object {
      return const {};
    }
  }

  Future<void> _syncCoverHue(Track track) async {
    try {
      final prepared = await ArtworkPaletteExtractor.resolve(track.coverUrl);
      if (ref.mounted &&
          state.currentTrack == track &&
          state.currentTrack?.coverUrl == track.coverUrl) {
        ref
            .read(appSettingsProvider.notifier)
            .updateActiveCoverSeed(prepared.colors.seedArgb);
      }
    } catch (_) {}
  }

  Future<void> clearRecentPlays({MusicPlatformId? platform}) async {
    if (platform == null) {
      state = state.copyWith(recentTracks: const []);
      await _prefs.remove(_kRecentKey);
      return;
    }
    final remaining = state.recentTracks
        .where((t) => t.platform != platform)
        .toList(growable: false);
    state = state.copyWith(recentTracks: List<Track>.unmodifiable(remaining));
    if (remaining.isEmpty) {
      await _prefs.remove(_kRecentKey);
    } else {
      await _saveTrackList(_kRecentKey, remaining);
    }
  }

  static List<Track> _decodeTrackList(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return const [];
    try {
      final list = jsonDecode(rawJson) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(Track.fromNeteaseJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveTrackList(String key, List<Track> tracks) async {
    final encoded = jsonEncode(tracks.map((t) => t.toJson()).toList());
    await _prefs.setString(key, encoded);
  }
}
