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

  String get formattedPosition => formatClockSeconds(positionMs ~/ 1000);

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

@immutable
class SpokenHistoryItem {
  const SpokenHistoryItem({
    required this.track,
    required this.breakSecond,
    required this.durationSec,
    required this.updatedAtMs,
    this.periodLabel,
    this.fromCloud = false,
    this.completed = false,
  });

  final Track track;
  final int breakSecond;
  final int durationSec;
  final int updatedAtMs;
  final String? periodLabel;
  final bool fromCloud;
  final bool completed;

  double get ratio =>
      durationSec <= 0 ? 0.0 : (breakSecond / durationSec).clamp(0.0, 1.0);

  Duration get resumePosition {
    if (completed || breakSecond < 3) return Duration.zero;
    if (durationSec > 15 && breakSecond >= durationSec - 5) {
      return Duration.zero;
    }
    return Duration(seconds: breakSecond);
  }

  String get progressLabel {
    if (completed) return '已听完';
    if (breakSecond >= 3) {
      final pct = durationSec > 0
          ? ' · ${(ratio * 100).clamp(1, 99).round()}%'
          : '';
      return '已听 ${formatClockSeconds(breakSecond)}$pct';
    }
    return '刚刚收听';
  }
}

/// Fetches the signed-in user's Ximalaya cloud listening history and
/// automatically merges newer breakpoints into [listeningProgressProvider].
final ximalayaCloudHistoryProvider =
    FutureProvider<List<XimalayaCloudHistoryEntry>>((ref) async {
      final uid = ref.watch(
        appSettingsProvider.select((s) => s.ximalayaAccountProfile?.uid),
      );
      if (uid == null) return const [];
      final entries = await ref
          .watch(ximalayaClientProvider)
          .fetchCloudPlayHistory();
      if (ref.mounted && entries.isNotEmpty) {
        Future.microtask(() {
          if (ref.mounted) {
            ref
                .read(listeningProgressProvider.notifier)
                .mergeCloudHistory(entries);
          }
        });
      }
      return entries;
    });

/// Merges Ximalaya cloud history entries with local recent spoken tracks and
/// local breakpoint progress into one deduplicated, newest-first timeline.
List<SpokenHistoryItem> mergeSpokenHistory({
  required List<XimalayaCloudHistoryEntry> cloud,
  required List<Track> localRecent,
  required ListeningProgressState progress,
}) {
  final now = DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final yesterdayStart = todayStart.subtract(const Duration(days: 1));

  String? periodFromMs(int ms) {
    if (ms <= 0) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    if (!dt.isBefore(todayStart)) return '今天';
    if (!dt.isBefore(yesterdayStart)) return '昨天';
    return '更早';
  }

  final byTrackId = <int, SpokenHistoryItem>{};
  final sortRank = <int, int>{};

  for (var i = 0; i < cloud.length; i++) {
    final c = cloud[i];
    if (c.trackId <= 0) continue;
    final localProg = progress.trackOf(c.trackId);
    final useLocalProg =
        localProg != null &&
        (c.updatedAtMs <= 0 || localProg.updatedAtMs >= c.updatedAtMs);
    final durSec = math.max(
      c.durationSec,
      localProg != null ? localProg.durationMs ~/ 1000 : 0,
    );
    final breakSec = useLocalProg
        ? (localProg.positionMs ~/ 1000)
        : c.breakSecond;
    final completed = useLocalProg ? localProg.completed : c.completed;
    final effectiveTs = math.max(c.updatedAtMs, localProg?.updatedAtMs ?? 0);
    final track = c.toTrack();
    byTrackId[c.trackId] = SpokenHistoryItem(
      track: Track(
        id: track.id,
        name: track.name,
        artists: track.artists,
        album: track.album,
        durationMs: durSec * 1000,
        platform: MusicPlatformId.ximalaya,
        orderNo: track.orderNo,
        isPaid: track.isPaid,
        isFree: track.isFree,
        breakSecond: breakSec > 0 ? breakSec : null,
      ),
      breakSecond: breakSec,
      durationSec: durSec,
      updatedAtMs: effectiveTs,
      periodLabel: c.periodLabel,
      fromCloud: true,
      completed: completed,
    );
    // Preserve server bucket ordering when timestamps are missing.
    final bucketBoost = switch (c.periodGroup) {
      'today' => 300000,
      'yesterday' => 200000,
      _ => 100000,
    };
    sortRank[c.trackId] = bucketBoost - i;
  }

  for (var i = 0; i < localRecent.length; i++) {
    final t = localRecent[i];
    if (t.platform != MusicPlatformId.ximalaya || t.id <= 0) continue;
    final prog = progress.trackOf(t.id);
    final existing = byTrackId[t.id];
    final durSec = math.max(
      t.durationMs ~/ 1000,
      math.max(
        existing?.durationSec ?? 0,
        prog != null ? prog.durationMs ~/ 1000 : 0,
      ),
    );
    final localPosSec = prog != null
        ? (prog.positionMs ~/ 1000)
        : (t.breakSecond ?? 0);
    final localTs = prog?.updatedAtMs ?? 0;

    if (existing != null) {
      final preferLocal = localTs > existing.updatedAtMs;
      byTrackId[t.id] = SpokenHistoryItem(
        track: Track(
          id: t.id,
          name: t.name.isNotEmpty ? t.name : existing.track.name,
          artists: t.artists.isNotEmpty ? t.artists : existing.track.artists,
          album: AlbumRef(
            id: t.album.id > 0 ? t.album.id : existing.track.album.id,
            name: t.album.name.isNotEmpty
                ? t.album.name
                : existing.track.album.name,
            coverUrl: t.album.coverUrl ?? existing.track.album.coverUrl,
            artistName: t.album.artistName ?? existing.track.album.artistName,
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: durSec * 1000,
          platform: MusicPlatformId.ximalaya,
          orderNo: t.orderNo ?? existing.track.orderNo,
          isPaid: t.isPaid || existing.track.isPaid,
          isFree: t.isFree && existing.track.isFree,
          isVipFree: t.isVipFree,
          breakSecond: preferLocal
              ? (localPosSec > 0 ? localPosSec : null)
              : (existing.breakSecond > 0 ? existing.breakSecond : null),
        ),
        breakSecond: preferLocal ? localPosSec : existing.breakSecond,
        durationSec: durSec,
        updatedAtMs: math.max(localTs, existing.updatedAtMs),
        periodLabel: preferLocal
            ? (periodFromMs(localTs) ?? existing.periodLabel)
            : existing.periodLabel,
        fromCloud: true,
        completed: preferLocal ? (prog?.completed ?? false) : existing.completed,
      );
    } else {
      byTrackId[t.id] = SpokenHistoryItem(
        track: t,
        breakSecond: localPosSec,
        durationSec: durSec,
        updatedAtMs: localTs,
        periodLabel: periodFromMs(localTs),
        fromCloud: false,
        completed: prog?.completed ?? false,
      );
      sortRank[t.id] = 250000 - i;
    }
  }

  final items = byTrackId.values.toList();
  items.sort((a, b) {
    if (a.updatedAtMs != b.updatedAtMs &&
        (a.updatedAtMs > 0 || b.updatedAtMs > 0)) {
      return b.updatedAtMs.compareTo(a.updatedAtMs);
    }
    return (sortRank[b.track.id] ?? 0).compareTo(sortRank[a.track.id] ?? 0);
  });
  return items;
}

/// Deduplicates a spoken listening timeline by album so Home's "继续收听"
/// shelf shows one resume card per audiobook/podcast (most recent episode).
List<SpokenHistoryItem> latestPerAlbumHistory(
  List<SpokenHistoryItem> timeline, {
  int limit = 10,
}) {
  final seenAlbums = <int>{};
  final out = <SpokenHistoryItem>[];
  for (final item in timeline) {
    final key = item.track.album.id > 0 ? item.track.album.id : -item.track.id;
    if (seenAlbums.add(key)) {
      out.add(item);
      if (out.length >= limit) break;
    }
  }
  return out;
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
    return mergeCloudHistory(remote);
  }

  /// Merges already-fetched [remote] cloud history records into local progress.
  int mergeCloudHistory(List<XimalayaCloudHistoryEntry> remote) {
    if (remote.isEmpty) return 0;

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
            orderNo: item.orderNo,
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
