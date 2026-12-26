import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/artwork_palette.dart';
import '../models/lyric_models.dart';
import '../models/music_models.dart';
import '../providers/netease_client.dart';
import '../settings/app_settings.dart';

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

final playerControllerProvider =
    NotifierProvider<PlayerController, PlaybackState>(PlayerController.new);

class PlayerController extends Notifier<PlaybackState> {
  static const _kLikedKey = 'flow_local_liked_tracks_v1';
  static const _kRecentKey = 'flow_local_recent_tracks_v1';
  static const _kVolumeKey = 'flow_player_volume_v1';

  AudioPlayer? _audioPlayer;
  final List<StreamSubscription<dynamic>> _subs = [];
  int _loadGeneration = 0;

  Duration _anchorPosition = Duration.zero;
  DateTime _anchorTimestamp = DateTime.now();

  @override
  PlaybackState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final savedVolume = (prefs.getDouble(_kVolumeKey) ?? 0.85).clamp(0.0, 1.0);
    final liked = _decodeTrackList(prefs.getString(_kLikedKey));
    final recent = _decodeTrackList(prefs.getString(_kRecentKey));

    _initAudioEngine(savedVolume);
    ref.onDispose(_disposeAudioEngine);

    final initialTrack = recent.firstOrNull;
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

  void _initAudioEngine(double initialVolume) {
    _disposeAudioEngine();
    if (!ref.read(audioEngineEnabledProvider)) {
      return;
    }
    try {
      final player = AudioPlayer();
      _audioPlayer = player;
      player.setVolume(initialVolume).ignore();
      player.setReleaseMode(ReleaseMode.stop).ignore();

      _subs.add(
        player.onPositionChanged.listen((pos) {
          _anchorPosition = pos;
          _anchorTimestamp = DateTime.now();
          state = state.copyWith(position: pos);
        }),
      );

      _subs.add(
        player.onDurationChanged.listen((dur) {
          if (dur.inMilliseconds > 0) {
            state = state.copyWith(duration: dur);
          }
        }),
      );

      _subs.add(
        player.onPlayerStateChanged.listen((pState) {
          final playing = pState == PlayerState.playing;
          _anchorPosition = state.position;
          _anchorTimestamp = DateTime.now();
          state = state.copyWith(isPlaying: playing);
        }),
      );

      _subs.add(
        player.onPlayerComplete.listen((_) {
          _handleTrackCompleted();
        }),
      );
    } catch (_) {
      // Safe fallback in headless unit tests without platform channels
      _audioPlayer = null;
    }
  }

  void _disposeAudioEngine() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    final p = _audioPlayer;
    _audioPlayer = null;
    if (p != null) {
      p.dispose().ignore();
    }
  }

  /// High-cadence interpolated playback timestamp (in ms) for smooth 60fps
  /// word-by-word karaoke highlighting without rebuilding the whole widget tree.
  int interpolatedPositionMs() {
    if (!state.isPlaying) {
      return state.position.inMilliseconds;
    }
    final elapsedMs = DateTime.now().difference(_anchorTimestamp).inMilliseconds;
    final raw = _anchorPosition.inMilliseconds + elapsedMs.clamp(0, 1200);
    final maxMs = state.duration.inMilliseconds;
    if (maxMs > 0) {
      return raw.clamp(0, maxMs);
    }
    return raw;
  }

  Future<void> playQueue(
    List<Track> tracks, {
    int initialIndex = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    final safeIdx = initialIndex.clamp(0, tracks.length - 1);
    if (shuffle) {
      state = state.copyWith(repeatMode: PlaybackRepeatMode.shuffle);
    }
    state = state.copyWith(queue: List<Track>.unmodifiable(tracks));
    await _loadAndPlayIndex(safeIdx);
  }

  Future<void> playSingleTrack(Track track) async {
    final existingIdx = state.queue.indexWhere((t) => t.id == track.id);
    if (existingIdx >= 0) {
      await _loadAndPlayIndex(existingIdx);
      return;
    }
    final nextQueue = <Track>[track, ...state.queue];
    state = state.copyWith(queue: List<Track>.unmodifiable(nextQueue));
    await _loadAndPlayIndex(0);
  }

  Future<void> jumpToIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _loadAndPlayIndex(index);
  }

  Future<void> _loadAndPlayIndex(
    int index, {
    AudioQualityLevel? overrideQuality,
  }) async {
    if (index < 0 || index >= state.queue.length) return;
    final track = state.queue[index];
    final token = ++_loadGeneration;

    _anchorPosition = Duration.zero;
    _anchorTimestamp = DateTime.now();

    state = state.copyWith(
      currentTrack: track,
      currentIndex: index,
      isLoading: true,
      isPlaying: false,
      position: Duration.zero,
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

    // Fetch lyrics & hot comments concurrently without blocking audio startup
    final settings = ref.read(appSettingsProvider);
    unawaited(_loadLyricsAndComments(track, token, settings.preferAmllTtml));

    try {
      final quality = overrideQuality ?? settings.preferredQuality;
      final stream = await _client.resolveStream(
        track,
        preferredQuality: quality,
      );
      if (token != _loadGeneration) return;

      if (stream == null || stream.url.isEmpty) {
        await _audioPlayer?.stop();
        state = state.copyWith(
          isLoading: false,
          isPlaying: false,
          errorMessage: '该曲目暂无可用音源（可能需要登录网易云 VIP 账号）',
        );
        return;
      }

      state = state.copyWith(streamInfo: stream);
      final player = _audioPlayer;
      if (player != null) {
        await player.stop();
        await player.play(UrlSource(stream.url));
      }
      if (token != _loadGeneration) return;

      _anchorPosition = Duration.zero;
      _anchorTimestamp = DateTime.now();
      state = state.copyWith(isLoading: false, isPlaying: true);
    } catch (e) {
      if (token != _loadGeneration) return;
      state = state.copyWith(
        isLoading: false,
        isPlaying: false,
        errorMessage: '播放失败：$e',
      );
    }
  }

  Future<void> switchQuality(AudioQualityLevel newQuality) async {
    await ref.read(appSettingsProvider.notifier).setPreferredQuality(newQuality);
    if (!state.hasTrack || state.currentIndex < 0) return;
    final resumePos = state.position;
    await _loadAndPlayIndex(state.currentIndex, overrideQuality: newQuality);
    if (resumePos.inMilliseconds > 1500 && state.isPlaying) {
      await seek(resumePos);
    }
  }

  Future<void> _loadLyricsAndComments(
    Track track,
    int token,
    bool preferAmll,
  ) async {
    try {
      final lyricsFuture = _client.fetchLyrics(
        track,
        preferAmllTtml: preferAmll,
      );
      final commentsFuture = _client.fetchHotComments(track.id, limit: 25);

      final lyrics = await lyricsFuture;
      if (token == _loadGeneration) {
        state = state.copyWith(lyrics: lyrics, isLoadingLyrics: false);
      }

      final comments = await commentsFuture;
      if (token == _loadGeneration) {
        state = state.copyWith(comments: comments, isLoadingComments: false);
      }
    } catch (_) {
      if (token == _loadGeneration) {
        state = state.copyWith(
          isLoadingLyrics: false,
          isLoadingComments: false,
        );
      }
    }
  }

  Future<void> togglePlayPause() async {
    final track = state.currentTrack;
    if (track == null) return;

    if (state.streamInfo == null && !state.isLoading) {
      final idx = state.currentIndex >= 0 ? state.currentIndex : 0;
      await _loadAndPlayIndex(idx);
      return;
    }

    final player = _audioPlayer;
    if (player == null) return;

    if (state.isPlaying) {
      await player.pause();
      state = state.copyWith(isPlaying: false);
    } else {
      await player.resume();
      _anchorPosition = state.position;
      _anchorTimestamp = DateTime.now();
      state = state.copyWith(isPlaying: true);
    }
  }

  Future<void> seek(Duration target) async {
    final maxMs = state.duration.inMilliseconds;
    final clamped = maxMs > 0
        ? Duration(milliseconds: target.inMilliseconds.clamp(0, maxMs))
        : target;
    _anchorPosition = clamped;
    _anchorTimestamp = DateTime.now();
    state = state.copyWith(position: clamped);
    await _audioPlayer?.seek(clamped);
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    state = state.copyWith(volume: clamped);
    await _audioPlayer?.setVolume(clamped);
    await _prefs.setDouble(_kVolumeKey, clamped);
  }

  void cycleRepeatMode() {
    final next = switch (state.repeatMode) {
      PlaybackRepeatMode.loopAll => PlaybackRepeatMode.repeatOne,
      PlaybackRepeatMode.repeatOne => PlaybackRepeatMode.shuffle,
      PlaybackRepeatMode.shuffle => PlaybackRepeatMode.loopAll,
    };
    state = state.copyWith(repeatMode: next);
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    if (state.queue.length == 1) {
      await _loadAndPlayIndex(0);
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

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 4) {
      await seek(Duration.zero);
      return;
    }
    final prevIndex =
        (state.currentIndex - 1 + state.queue.length) % state.queue.length;
    await _loadAndPlayIndex(prevIndex);
  }

  void _handleTrackCompleted() {
    if (state.repeatMode == PlaybackRepeatMode.repeatOne &&
        state.currentIndex >= 0) {
      unawaited(_loadAndPlayIndex(state.currentIndex));
    } else {
      unawaited(next());
    }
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
      if (state.currentTrack?.id == track.id) {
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
