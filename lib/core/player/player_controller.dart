import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/artwork_palette.dart';
import '../library/saved_collections.dart';
import '../models/lyric_models.dart';
import '../models/music_models.dart';
import '../providers/netease_client.dart';
import '../settings/app_settings.dart';
import 'playback_output.dart';
import 'playback_timeline.dart';

enum PlaybackRepeatMode {
  loopAll('列表循环'),
  repeatOne('单曲循环'),
  shuffle('随机播放');

  const PlaybackRepeatMode(this.label);
  final String label;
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
    this.repeatMode = PlaybackRepeatMode.loopAll,
    this.streamInfo,
    this.lyrics = ParsedLyrics.empty,
    this.isLoadingLyrics = false,
    this.comments = const [],
    this.isLoadingComments = false,
    this.errorMessage,
    this.likedTracks = const [],
    this.recentTracks = const [],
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
  final PlaybackRepeatMode repeatMode;
  final SongStreamInfo? streamInfo;
  final ParsedLyrics lyrics;
  final bool isLoadingLyrics;
  final List<SongComment> comments;
  final bool isLoadingComments;
  final String? errorMessage;
  final List<Track> likedTracks;
  final List<Track> recentTracks;

  bool get hasTrack => currentTrack != null;

  bool isLiked(Track? track) {
    if (track == null) return false;
    return likedTracks.any((t) => t.id == track.id);
  }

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
    PlaybackRepeatMode? repeatMode,
    SongStreamInfo? streamInfo,
    bool clearStreamInfo = false,
    ParsedLyrics? lyrics,
    bool? isLoadingLyrics,
    List<SongComment>? comments,
    bool? isLoadingComments,
    String? errorMessage,
    bool clearError = false,
    List<Track>? likedTracks,
    List<Track>? recentTracks,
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
      repeatMode: repeatMode ?? this.repeatMode,
      streamInfo: clearStreamInfo ? null : (streamInfo ?? this.streamInfo),
      lyrics: lyrics ?? this.lyrics,
      isLoadingLyrics: isLoadingLyrics ?? this.isLoadingLyrics,
      comments: comments ?? this.comments,
      isLoadingComments: isLoadingComments ?? this.isLoadingComments,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      likedTracks: likedTracks ?? this.likedTracks,
      recentTracks: recentTracks ?? this.recentTracks,
    );
  }
}

final audioEngineEnabledProvider = Provider<bool>((ref) => true);
final playbackOutputFactoryProvider = Provider<PlaybackOutput Function()>(
  (ref) => PlaybackOutput.native,
);

final playerControllerProvider =
    NotifierProvider<PlayerController, PlaybackState>(PlayerController.new);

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
        s.repeatMode,
        s.streamInfo,
        s.comments,
        s.isLoadingComments,
        s.errorMessage,
        s.likedTracks,
      ),
    ),
  );
  return ref.read(playerControllerProvider);
});

final libraryPresentationProvider = Provider<PlaybackState>((ref) {
  ref.watch(
    playerControllerProvider.select(
      (s) => (s.currentTrack, s.likedTracks, s.recentTracks),
    ),
  );
  return ref.read(playerControllerProvider);
});

class PlayerController extends Notifier<PlaybackState> {
  static const _kLikedKey = 'flow_local_liked_tracks_v1';
  static const _kRecentKey = 'flow_local_recent_tracks_v1';
  static const _kVolumeKey = 'flow_player_volume_v1';

  PlaybackSession? _session;
  late PlaybackTimeline timeline;
  int _loadGeneration = 0;
  int _metadataGeneration = 0;
  int _command = 0;
  int _playlistTicket = 0;
  Track? _upNext;
  Timer? _persistVolume;
  double? _unsavedVolume;
  int get transportRevision => _command;
  PlaybackRepeatMode _beforeShuffle = PlaybackRepeatMode.loopAll;

  @override
  PlaybackState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final savedVolume = (prefs.getDouble(_kVolumeKey) ?? 0.85).clamp(0.0, 1.0);
    final liked = _decodeTrackList(prefs.getString(_kLikedKey));
    final recent = _decodeTrackList(prefs.getString(_kRecentKey));

    final initialTrack = recent.firstOrNull;
    timeline = PlaybackTimeline()
      ..reset(initialTrack?.duration ?? Duration.zero);
    ref.onDispose(() {
      _loadGeneration++;
      _metadataGeneration++;
      _command++;
      _session?.dispose();
      _session = null;
      _persistVolume?.cancel();
      _saveVolume(prefs);
      timeline.dispose();
    });
    if (initialTrack != null) {
      unawaited(_syncCoverHue(initialTrack));
    }

    return PlaybackState(
      volume: savedVolume,
      likedTracks: liked,
      recentTracks: recent,
      currentTrack: initialTrack,
      queue: recent,
      currentIndex: recent.isEmpty ? -1 : 0,
      duration: initialTrack?.duration ?? Duration.zero,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  NeteaseClient get _client => ref.read(neteaseClientProvider);

  bool _current(int token) => ref.mounted && token == _loadGeneration;

  int interpolatedPositionMs() => timeline.position.inMilliseconds;

  PlaybackSession _newSession(int token) => PlaybackSession(
    output: ref.read(playbackOutputFactoryProvider)(),
    pollInterval: PlaybackTimeline.pollInterval,
    onSample: (position) {
      if (!_current(token)) return;
      timeline.sample(position);
      final total = state.duration;
      final next = total > Duration.zero && position > total ? total : position;
      if (state.position != next) state = state.copyWith(position: next);
    },
    onDuration: (duration) {
      if (!_current(token) || duration == state.duration) return;
      timeline.setDuration(duration);
      state = state.copyWith(duration: duration, position: timeline.position);
    },
    onPlaying: (playing) {
      if (!_current(token)) return;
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
    onError: (error) => _loadFailed(token, '播放失败：$error'),
  );

  void _loadFailed(int token, String error) {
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
    );
  }

  /// A slow playlist must not replace a newer queue or undo a pause/seek.
  /// Keep the current recording running until the new list is ready.
  Future<String?> playPlaylist(int id) async {
    final ticket = ++_playlistTicket;
    final command = _command;
    bool current() =>
        ref.mounted && ticket == _playlistTicket && command == _command;
    try {
      final detail = await _client.fetchPlaylistDetail(id);
      if (!current()) return null;
      if (detail.tracks.isEmpty) return '这个歌单暂无可播放的歌曲';
      await playQueue(detail.tracks);
    } catch (_) {
      if (current()) return '歌单加载失败，请稍后重试';
    }
    return null;
  }

  Future<void> selectTrack(List<Track> tracks, int index) {
    if (index < 0 || index >= tracks.length) return Future.value();
    if (state.currentIndex == index &&
        (state.isLoading || state.streamInfo != null) &&
        listEquals(state.queue, tracks)) {
      return togglePlayPause();
    }
    return playQueue(tracks, initialIndex: index);
  }

  Future<void> playQueue(
    List<Track> tracks, {
    int initialIndex = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    final safeIdx = initialIndex.clamp(0, tracks.length - 1);
    if (shuffle && state.repeatMode != PlaybackRepeatMode.shuffle) {
      toggleShuffle();
    }
    await _loadAndPlayIndex(safeIdx, queue: List<Track>.unmodifiable(tracks));
  }

  Future<void> playSingleTrack(Track track) async {
    final existingIdx = state.queue.indexWhere((t) => t.id == track.id);
    if (existingIdx >= 0) {
      await _loadAndPlayIndex(existingIdx);
      return;
    }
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
    bool playWhenReady = true,
    bool preserveTrack = false,
  }) async {
    final tracks = queue ?? state.queue;
    if (index < 0 || index >= tracks.length) return;
    final track = tracks[index];
    final token = ++_loadGeneration;
    _command++;
    _session?.dispose();
    _session = null;
    if (preserveTrack) {
      // A quality change is still the same recording. Keep the queue,
      // palette, lyric scroll position, and playhead through preparation.
      timeline.setPlaying(false);
      timeline.seek(startAt);
      state = state.copyWith(
        isLoading: true,
        playWhenReady: playWhenReady,
        position: startAt,
        clearError: true,
      );
    } else {
      if (queue != null || _upNext == track) _upNext = null;
      timeline.reset(track.duration, position: startAt);
      state = state.copyWith(
        currentTrack: track,
        queue: tracks,
        currentIndex: index,
        playWhenReady: playWhenReady,
        isLoading: true,
        isPlaying: false,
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
      unawaited(_syncCoverHue(track));
      unawaited(
        _loadLyricsAndComments(
          track,
          ++_metadataGeneration,
          ref.read(appSettingsProvider).preferAmllTtml,
        ),
      );
    }

    try {
      final quality =
          overrideQuality ?? ref.read(appSettingsProvider).preferredQuality;
      final stream = await _client.resolveStream(
        track,
        preferredQuality: quality,
      );
      if (!_current(token)) return;
      if (stream == null || stream.url.isEmpty) {
        _loadFailed(token, '该曲目暂无可用音源（可能需要登录网易云 VIP 账号）');
        return;
      }
      state = state.copyWith(streamInfo: stream);
      if (ref.read(audioEngineEnabledProvider)) {
        final session = _session = _newSession(token);
        await session.open(
          stream.url,
          state.volume,
          position: timeline.position,
          playing: state.playWhenReady,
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
      final lyrics = await _client.fetchLyrics(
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
      final comments = await _client.fetchHotComments(track.id, limit: 25);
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

  // System media keys may repeat. Never interpret "pause" as a toggle,
  // even during a slow URL resolution or an in-flight decoder command.
  Future<void> _setPlaying(bool requested) async {
    _playlistTicket++;
    if (!state.hasTrack || state.playWhenReady == requested) return;
    if (state.streamInfo == null && !state.isLoading) {
      if (!requested) return;
      final idx = state.currentIndex >= 0 ? state.currentIndex : 0;
      await _loadAndPlayIndex(idx, startAt: timeline.position);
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

  /// Release native playback and invalidate pending loads. The next play
  /// resumes the same queue and head, including after a notification stop.
  void stop() {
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

  void toggleShuffle() {
    final current = state.repeatMode;
    if (current != PlaybackRepeatMode.shuffle) _beforeShuffle = current;
    state = state.copyWith(
      repeatMode: current == PlaybackRepeatMode.shuffle
          ? _beforeShuffle
          : PlaybackRepeatMode.shuffle,
    );
  }

  void toggleRepeatOne() {
    state = state.copyWith(
      repeatMode: state.repeatMode == PlaybackRepeatMode.repeatOne
          ? PlaybackRepeatMode.loopAll
          : PlaybackRepeatMode.repeatOne,
    );
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    if (state.queue.length == 1) {
      await _loadAndPlayIndex(0);
      return;
    }
    final chosen = _upNext;
    _upNext = null;
    final index = chosen == null ? -1 : state.queue.indexOf(chosen);
    if (index >= 0 && index != state.currentIndex) {
      await _loadAndPlayIndex(index);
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
    if (_upNext == null &&
        state.repeatMode == PlaybackRepeatMode.repeatOne &&
        state.currentIndex >= 0) {
      unawaited(_loadAndPlayIndex(state.currentIndex));
    } else {
      unawaited(next());
    }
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
    final exists = state.likedTracks.any((t) => t.id == track.id);
    final updated = exists
        ? state.likedTracks.where((t) => t.id != track.id).toList()
        : <Track>[track, ...state.likedTracks];
    state = state.copyWith(likedTracks: List<Track>.unmodifiable(updated));
    await _saveTrackList(_kLikedKey, updated);
  }

  void _recordRecentPlay(Track track) {
    final updated = <Track>[
      track,
      ...state.recentTracks.where((t) => t.id != track.id),
    ].take(120).toList();
    state = state.copyWith(recentTracks: List<Track>.unmodifiable(updated));
    unawaited(_saveTrackList(_kRecentKey, updated));
  }

  Future<void> _syncCoverHue(Track track) async {
    try {
      final prepared = await ArtworkPaletteExtractor.resolve(track.coverUrl);
      if (ref.mounted &&
          state.currentTrack?.id == track.id &&
          state.currentTrack?.coverUrl == track.coverUrl) {
        ref
            .read(appSettingsProvider.notifier)
            .updateActiveCoverSeed(prepared.colors.seedArgb);
      }
    } catch (_) {}
  }

  Future<void> clearRecentPlays() async {
    state = state.copyWith(recentTracks: const []);
    await _prefs.remove(_kRecentKey);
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
