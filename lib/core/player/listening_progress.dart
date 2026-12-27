import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../providers/ximalaya_client.dart';
import '../settings/app_settings.dart';

@immutable
class TrackProgressRecord {
  const TrackProgressRecord({
    required this.trackId,
    required this.albumId,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAtMs,
    this.completed = false,
  });

  final int trackId;
  final int albumId;
  final int positionMs;
  final int durationMs;
  final int updatedAtMs;
  final bool completed;

  double get ratio =>
      durationMs <= 0 ? 0.0 : (positionMs / durationMs).clamp(0.0, 1.0);

  Map<String, dynamic> toJson() => {
    't': trackId,
    'a': albumId,
    'p': positionMs,
    'd': durationMs,
    'u': updatedAtMs,
    if (completed) 'c': true,
  };

  factory TrackProgressRecord.fromJson(Map<String, dynamic> json) {
    return TrackProgressRecord(
      trackId: (json['t'] as num?)?.toInt() ?? 0,
      albumId: (json['a'] as num?)?.toInt() ?? 0,
      positionMs: (json['p'] as num?)?.toInt() ?? 0,
      durationMs: (json['d'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['u'] as num?)?.toInt() ?? 0,
      completed: json['c'] == true,
    );
  }
}

@immutable
class AlbumResumeRecord {
  const AlbumResumeRecord({
    required this.albumId,
    required this.trackId,
    required this.trackTitle,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAtMs,
    this.orderNo,
  });

  final int albumId;
  final int trackId;
  final int? orderNo;
  final String trackTitle;
  final int positionMs;
  final int durationMs;
  final int updatedAtMs;

  String get formattedPosition {
    final totalSec = math.max(0, positionMs ~/ 1000);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
    'a': albumId,
    't': trackId,
    if (orderNo != null) 'o': orderNo,
    'n': trackTitle,
    'p': positionMs,
    'd': durationMs,
    'u': updatedAtMs,
  };

  factory AlbumResumeRecord.fromJson(Map<String, dynamic> json) {
    return AlbumResumeRecord(
      albumId: (json['a'] as num?)?.toInt() ?? 0,
      trackId: (json['t'] as num?)?.toInt() ?? 0,
      orderNo: (json['o'] as num?)?.toInt(),
      trackTitle: (json['n'] ?? '').toString(),
      positionMs: (json['p'] as num?)?.toInt() ?? 0,
      durationMs: (json['d'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['u'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class ListeningProgressState {
  const ListeningProgressState({
    this.tracks = const {},
    this.albums = const {},
  });

  final Map<int, TrackProgressRecord> tracks;
  final Map<int, AlbumResumeRecord> albums;

  TrackProgressRecord? trackOf(int trackId) => tracks[trackId];
  AlbumResumeRecord? albumOf(int albumId) => albums[albumId];
}

final listeningProgressProvider =
    NotifierProvider<ListeningProgressNotifier, ListeningProgressState>(
      ListeningProgressNotifier.new,
    );

/// Local + Ximalaya Cloud listening breakpoint persistence (`断点续播`).
class ListeningProgressNotifier extends Notifier<ListeningProgressState> {
  static const _kTracksKey = 'flow_xm_track_progress_v1';
  static const _kAlbumsKey = 'flow_xm_album_resume_v1';
  static const _maxTrackEntries = 400;
  static const _maxAlbumEntries = 160;

  Timer? _saveDebounce;
  ListeningProgressState? _unsavedSnapshot;

  @override
  ListeningProgressState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final tracks = _decodeTracks(prefs.getString(_kTracksKey));
    final albums = _decodeAlbums(prefs.getString(_kAlbumsKey));

    ref.onDispose(() {
      _saveDebounce?.cancel();
      final snapshot = _unsavedSnapshot;
      _unsavedSnapshot = null;
      if (snapshot != null) {
        unawaited(_persist(prefs, snapshot));
      }
    });

    return ListeningProgressState(tracks: tracks, albums: albums);
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  XimalayaClient get _xmClient => ref.read(ximalayaClientProvider);

  /// Determines the best resume offset for a Ximalaya episode, combining
  /// local progress with any `breakSecond` returned by Ximalaya cloud.
  Duration resumeOffsetFor(Track track) {
    if (track.platform != MusicPlatformId.ximalaya) return Duration.zero;
    final local = state.tracks[track.id];
    final totalMs = track.durationMs > 0
        ? track.durationMs
        : (local?.durationMs ?? 0);

    int candidateMs = 0;
    if (local != null) {
      if (local.completed) return Duration.zero;
      candidateMs = local.positionMs;
    }
    if (track.breakSecond != null && track.breakSecond! > 0) {
      final cloudMs = track.breakSecond! * 1000;
      if (local == null || cloudMs > candidateMs) {
        candidateMs = cloudMs;
      }
    }

    if (candidateMs < 3000) return Duration.zero;
    if (totalMs > 15000 && candidateMs >= totalMs - 7000) {
      return Duration.zero;
    }
    return Duration(milliseconds: candidateMs);
  }

  void recordProgress(
    Track track, {
    required Duration position,
    required Duration duration,
    bool completed = false,
    bool immediateSave = false,
    bool syncCloud = false,
    int startedAtMs = 0,
    int playedSeconds = 0,
  }) {
    if (track.platform != MusicPlatformId.ximalaya || track.id <= 0) return;

    final totalMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : track.durationMs;
    final posMs = totalMs > 0
        ? position.inMilliseconds.clamp(0, totalMs)
        : math.max(0, position.inMilliseconds);

    if (!completed && posMs < 2000 && state.tracks[track.id] == null) {
      return;
    }

    final isDone =
        completed || (totalMs > 20000 && posMs >= totalMs - 5000);
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final trackRec = TrackProgressRecord(
      trackId: track.id,
      albumId: track.album.id,
      positionMs: isDone ? totalMs : posMs,
      durationMs: totalMs,
      updatedAtMs: nowMs,
      completed: isDone,
    );

    final nextTracks = <int, TrackProgressRecord>{
      ...state.tracks,
      track.id: trackRec,
    };
    _trimTracks(nextTracks);

    final nextAlbums = <int, AlbumResumeRecord>{...state.albums};
    if (track.album.id > 0) {
      nextAlbums[track.album.id] = AlbumResumeRecord(
        albumId: track.album.id,
        trackId: track.id,
        orderNo: track.orderNo,
        trackTitle: track.name,
        positionMs: isDone ? 0 : posMs,
        durationMs: totalMs,
        updatedAtMs: nowMs,
      );
      _trimAlbums(nextAlbums);
    }

    state = ListeningProgressState(
      tracks: Map.unmodifiable(nextTracks),
      albums: Map.unmodifiable(nextAlbums),
    );
    _scheduleSave(immediate: immediateSave);

    if (syncCloud && _xmClient.hasLoginCookie) {
      unawaited(
        _xmClient.reportCloudPlayProgress(
          trackId: track.id,
          albumId: track.album.id,
          breakSecond: isDone ? 0 : (posMs ~/ 1000),
          durationSeconds: math.max(1, totalMs ~/ 1000),
          playedSeconds: math.max(1, playedSeconds),
          startedAtMs: startedAtMs,
        ),
      );
    }
  }

  /// Pulls cloud listening history from Ximalaya when logged in and merges
  /// entries that are newer than local records.
  Future<int> syncFromCloud() async {
    if (!_xmClient.hasLoginCookie) return 0;
    final remote = await _xmClient.fetchCloudPlayHistory();
    if (!ref.mounted || remote.isEmpty) return 0;

    final nextTracks = <int, TrackProgressRecord>{...state.tracks};
    final nextAlbums = <int, AlbumResumeRecord>{...state.albums};
    var merged = 0;

    for (final item in remote) {
      final existingTrack = nextTracks[item.trackId];
      final remoteTs = item.updatedAtMs > 0
          ? item.updatedAtMs
          : DateTime.now().millisecondsSinceEpoch;
      final durationMs = item.durationSec * 1000;
      final posMs = item.breakSecond * 1000;

      if (existingTrack == null || remoteTs > existingTrack.updatedAtMs) {
        final isDone = durationMs > 20000 && posMs >= durationMs - 5000;
        nextTracks[item.trackId] = TrackProgressRecord(
          trackId: item.trackId,
          albumId: item.albumId,
          positionMs: posMs,
          durationMs: durationMs,
          updatedAtMs: remoteTs,
          completed: isDone,
        );
        merged++;
      }

      if (item.albumId > 0) {
        final existingAlbum = nextAlbums[item.albumId];
        if (existingAlbum == null || remoteTs > existingAlbum.updatedAtMs) {
          nextAlbums[item.albumId] = AlbumResumeRecord(
            albumId: item.albumId,
            trackId: item.trackId,
            trackTitle: item.trackTitle,
            positionMs: posMs,
            durationMs: durationMs,
            updatedAtMs: remoteTs,
          );
        }
      }
    }

    if (merged > 0) {
      _trimTracks(nextTracks);
      _trimAlbums(nextAlbums);
      state = ListeningProgressState(
        tracks: Map.unmodifiable(nextTracks),
        albums: Map.unmodifiable(nextAlbums),
      );
      _scheduleSave(immediate: true);
    }
    return merged;
  }

  void _scheduleSave({required bool immediate}) {
    final snapshot = state;
    _saveDebounce?.cancel();
    if (immediate) {
      _unsavedSnapshot = null;
      unawaited(_persist(_prefs, snapshot));
    } else {
      _unsavedSnapshot = snapshot;
      _saveDebounce = Timer(const Duration(seconds: 3), () {
        if (!ref.mounted) return;
        _unsavedSnapshot = null;
        unawaited(_persist(_prefs, snapshot));
      });
    }
  }

  static Future<void> _persist(
    SharedPreferences prefs,
    ListeningProgressState snapshot,
  ) async {
    try {
      await prefs.setString(
        _kTracksKey,
        jsonEncode([for (final r in snapshot.tracks.values) r.toJson()]),
      );
      await prefs.setString(
        _kAlbumsKey,
        jsonEncode([for (final a in snapshot.albums.values) a.toJson()]),
      );
    } on Object {
      // Best-effort persistence.
    }
  }

  static void _trimTracks(Map<int, TrackProgressRecord> map) {
    if (map.length <= _maxTrackEntries) return;
    final sorted = map.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    map
      ..clear()
      ..addEntries(sorted.take(_maxTrackEntries).map((e) => MapEntry(e.trackId, e)));
  }

  static void _trimAlbums(Map<int, AlbumResumeRecord> map) {
    if (map.length <= _maxAlbumEntries) return;
    final sorted = map.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    map
      ..clear()
      ..addEntries(sorted.take(_maxAlbumEntries).map((e) => MapEntry(e.albumId, e)));
  }

  static Map<int, TrackProgressRecord> _decodeTracks(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final list = jsonDecode(raw) as List;
      final out = <int, TrackProgressRecord>{};
      for (final item in list.whereType<Map<String, dynamic>>()) {
        final rec = TrackProgressRecord.fromJson(item);
        if (rec.trackId > 0) out[rec.trackId] = rec;
      }
      return Map.unmodifiable(out);
    } on Object {
      return const {};
    }
  }

  static Map<int, AlbumResumeRecord> _decodeAlbums(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final list = jsonDecode(raw) as List;
      final out = <int, AlbumResumeRecord>{};
      for (final item in list.whereType<Map<String, dynamic>>()) {
        final rec = AlbumResumeRecord.fromJson(item);
        if (rec.albumId > 0) out[rec.albumId] = rec;
      }
      return Map.unmodifiable(out);
    } on Object {
      return const {};
    }
  }
}
