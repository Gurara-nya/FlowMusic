import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../providers/netease_client.dart';
import '../providers/ximalaya_client.dart';
import '../settings/app_settings.dart';
import 'listening_progress.dart';
import 'player_controller.dart';

@immutable
class RecentHistorySyncState {
  const RecentHistorySyncState({
    this.neteaseCloudSongs = const [],
    this.neteaseRecentCollections = const [],
    this.neteaseUserPlaylists = const [],
    this.ximalayaCloudHistory = const [],
    this.ximalayaSubscribedAlbums = const [],
    this.isSyncingNetease = false,
    this.isSyncingXimalaya = false,
    this.lastSyncedAtMs = 0,
  });

  final List<NeteaseCloudHistoryEntry> neteaseCloudSongs;
  final List<PlaylistSummary> neteaseRecentCollections;
  final List<PlaylistSummary> neteaseUserPlaylists;
  final List<XimalayaCloudHistoryEntry> ximalayaCloudHistory;
  final List<PlaylistSummary> ximalayaSubscribedAlbums;
  final bool isSyncingNetease;
  final bool isSyncingXimalaya;
  final int lastSyncedAtMs;

  bool get isSyncing => isSyncingNetease || isSyncingXimalaya;

  RecentHistorySyncState copyWith({
    List<NeteaseCloudHistoryEntry>? neteaseCloudSongs,
    List<PlaylistSummary>? neteaseRecentCollections,
    List<PlaylistSummary>? neteaseUserPlaylists,
    List<XimalayaCloudHistoryEntry>? ximalayaCloudHistory,
    List<PlaylistSummary>? ximalayaSubscribedAlbums,
    bool? isSyncingNetease,
    bool? isSyncingXimalaya,
    int? lastSyncedAtMs,
  }) {
    return RecentHistorySyncState(
      neteaseCloudSongs: neteaseCloudSongs ?? this.neteaseCloudSongs,
      neteaseRecentCollections:
          neteaseRecentCollections ?? this.neteaseRecentCollections,
      neteaseUserPlaylists: neteaseUserPlaylists ?? this.neteaseUserPlaylists,
      ximalayaCloudHistory: ximalayaCloudHistory ?? this.ximalayaCloudHistory,
      ximalayaSubscribedAlbums:
          ximalayaSubscribedAlbums ?? this.ximalayaSubscribedAlbums,
      isSyncingNetease: isSyncingNetease ?? this.isSyncingNetease,
      isSyncingXimalaya: isSyncingXimalaya ?? this.isSyncingXimalaya,
      lastSyncedAtMs: lastSyncedAtMs ?? this.lastSyncedAtMs,
    );
  }
}

/// Merges NetEase cloud play history with local device recent plays, ordering
/// items by known play timestamps while keeping newest local plays at the head.
List<Track> mergeNeteaseRecentTracks({
  required List<NeteaseCloudHistoryEntry> cloud,
  required List<Track> localRecent,
  Map<String, int> localTimestamps = const {},
  int limit = 80,
}) {
  if (cloud.isEmpty) {
    return localRecent
        .where((t) => t.platform == MusicPlatformId.netease)
        .take(limit)
        .toList(growable: false);
  }

  final byId = <int, Track>{};
  final score = <int, int>{};
  final newestCloudTs = cloud.fold<int>(
    0,
    (prev, e) => e.playedAtMs > prev ? e.playedAtMs : prev,
  );

  for (var i = 0; i < cloud.length; i++) {
    final entry = cloud[i];
    final t = entry.track;
    if (t.id <= 0 || byId.containsKey(t.id)) continue;
    byId[t.id] = t;
    score[t.id] = entry.playedAtMs > 0
        ? entry.playedAtMs
        : (newestCloudTs > 0 ? newestCloudTs - i - 1 : 200000 - i);
  }

  final neteaseLocal = localRecent
      .where((t) => t.platform == MusicPlatformId.netease && t.id > 0)
      .toList(growable: false);
  for (var i = 0; i < neteaseLocal.length; i++) {
    final t = neteaseLocal[i];
    final ts = localTimestamps['${t.platform.id}:${t.id}'] ?? 0;
    final existingScore = score[t.id];
    byId[t.id] = t;
    if (ts > 0) {
      if (existingScore == null || ts >= existingScore) {
        score[t.id] = ts;
      }
    } else if (existingScore == null) {
      // Legacy local history without explicit timestamp stays immediately visible.
      score[t.id] = (newestCloudTs > 0 ? newestCloudTs + 1000 : 300000) - i;
    }
  }

  final merged = byId.values.toList();
  merged.sort((a, b) => (score[b.id] ?? 0).compareTo(score[a.id] ?? 0));
  return merged.take(limit).toList(growable: false);
}

final recentHistorySyncProvider =
    NotifierProvider<RecentHistorySyncNotifier, RecentHistorySyncState>(
      RecentHistorySyncNotifier.new,
    );

class RecentHistorySyncNotifier extends Notifier<RecentHistorySyncState> {
  static const _kNeSongsCache = 'flow_ne_cloud_recent_songs_v1';
  static const _kNeColsCache = 'flow_ne_cloud_recent_cols_v1';
  static const _kNePlaylistsCache = 'flow_ne_user_playlists_v1';
  static const _kXmHistoryCache = 'flow_xm_cloud_history_v1';
  static const _kXmSubsCache = 'flow_xm_subscribed_albums_v1';

  int _neteaseToken = 0;
  int _ximalayaToken = 0;

  @override
  RecentHistorySyncState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final neUid = ref.watch(
      appSettingsProvider.select((s) => s.accountProfile?.userId),
    );
    final xmUid = ref.watch(
      appSettingsProvider.select((s) => s.ximalayaAccountProfile?.uid),
    );

    final cachedNeSongs = neUid != null
        ? _decodeNeSongs(prefs.getString(_kNeSongsCache))
        : const <NeteaseCloudHistoryEntry>[];
    final cachedNeCols = neUid != null
        ? _decodePlaylists(prefs.getString(_kNeColsCache))
        : const <PlaylistSummary>[];
    final cachedNePlaylists = neUid != null
        ? _decodePlaylists(prefs.getString(_kNePlaylistsCache))
        : const <PlaylistSummary>[];
    final cachedXmHistory = xmUid != null
        ? _decodeXmHistory(prefs.getString(_kXmHistoryCache))
        : const <XimalayaCloudHistoryEntry>[];
    final cachedXmSubs = xmUid != null
        ? _decodePlaylists(prefs.getString(_kXmSubsCache))
        : const <PlaylistSummary>[];

    if (neUid != null || xmUid != null) {
      Future.microtask(() {
        if (!ref.mounted) return;
        unawaited(syncAll(adoptLatestIfIdle: true));
      });
    }

    return RecentHistorySyncState(
      neteaseCloudSongs: cachedNeSongs,
      neteaseRecentCollections: cachedNeCols,
      neteaseUserPlaylists: cachedNePlaylists,
      ximalayaCloudHistory: cachedXmHistory,
      ximalayaSubscribedAlbums: cachedXmSubs,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  NeteaseClient get _neClient => ref.read(neteaseClientProvider);
  XimalayaClient get _xmClient => ref.read(ximalayaClientProvider);

  Future<void> syncAll({bool adoptLatestIfIdle = false}) async {
    await Future.wait([
      syncNetease(adoptLatestIfIdle: adoptLatestIfIdle),
      syncXimalaya(adoptLatestIfIdle: adoptLatestIfIdle),
    ]);
  }

  Future<void> syncNetease({bool adoptLatestIfIdle = false}) async {
    final profile = ref.read(appSettingsProvider).accountProfile;
    if (profile == null) {
      state = state.copyWith(
        neteaseCloudSongs: const [],
        neteaseRecentCollections: const [],
        neteaseUserPlaylists: const [],
        isSyncingNetease: false,
      );
      unawaited(_prefs.remove(_kNeSongsCache));
      unawaited(_prefs.remove(_kNeColsCache));
      unawaited(_prefs.remove(_kNePlaylistsCache));
      return;
    }

    final token = ++_neteaseToken;
    state = state.copyWith(isSyncingNetease: true);

    try {
      final results = await Future.wait<Object>([
        _neClient
            .fetchCloudRecentSongs(limit: 80, uid: profile.userId)
            .catchError((_) => const <NeteaseCloudHistoryEntry>[]),
        _neClient
            .fetchCloudRecentCollections(limit: 18)
            .catchError((_) => const <PlaylistSummary>[]),
        _neClient
            .fetchUserPlaylists(profile.userId)
            .catchError((_) => const <PlaylistSummary>[]),
        _neClient
            .fetchLikedTracks(profile.userId, limit: 100)
            .catchError((_) => const <Track>[]),
      ]);
      if (!ref.mounted || token != _neteaseToken) return;

      final songs = results[0] as List<NeteaseCloudHistoryEntry>;
      final recentCols = results[1] as List<PlaylistSummary>;
      final playlists = results[2] as List<PlaylistSummary>;
      final likedTracks = results[3] as List<Track>;

      final nextSongs = songs.isNotEmpty ? songs : state.neteaseCloudSongs;
      final nextCols = recentCols.isNotEmpty
          ? recentCols
          : state.neteaseRecentCollections;
      final nextPlaylists = playlists.isNotEmpty
          ? playlists
          : state.neteaseUserPlaylists;

      state = state.copyWith(
        neteaseCloudSongs: List.unmodifiable(nextSongs),
        neteaseRecentCollections: List.unmodifiable(nextCols),
        neteaseUserPlaylists: List.unmodifiable(nextPlaylists),
        isSyncingNetease: false,
        lastSyncedAtMs: DateTime.now().millisecondsSinceEpoch,
      );

      if (likedTracks.isNotEmpty) {
        ref
            .read(playerControllerProvider.notifier)
            .mergeCloudLikedTracks(likedTracks);
      }

      if (adoptLatestIfIdle && nextSongs.isNotEmpty) {
        final head = nextSongs.first;
        ref
            .read(playerControllerProvider.notifier)
            .adoptCloudResumeCandidate(
              head.track,
              position: Duration.zero,
              updatedAtMs: head.playedAtMs,
              fallbackQueue: [for (final e in nextSongs.take(30)) e.track],
            );
      }

      unawaited(_persistNetease(nextSongs, nextCols, nextPlaylists));
    } finally {
      if (ref.mounted && token == _neteaseToken && state.isSyncingNetease) {
        state = state.copyWith(isSyncingNetease: false);
      }
    }
  }

  Future<void> syncXimalaya({bool adoptLatestIfIdle = false}) async {
    final profile = ref.read(appSettingsProvider).ximalayaAccountProfile;
    if (profile == null) {
      state = state.copyWith(
        ximalayaCloudHistory: const [],
        ximalayaSubscribedAlbums: const [],
        isSyncingXimalaya: false,
      );
      unawaited(_prefs.remove(_kXmHistoryCache));
      unawaited(_prefs.remove(_kXmSubsCache));
      return;
    }

    final token = ++_ximalayaToken;
    state = state.copyWith(isSyncingXimalaya: true);

    try {
      final results = await Future.wait<Object>([
        _xmClient
            .fetchCloudPlayHistory()
            .catchError((_) => const <XimalayaCloudHistoryEntry>[]),
        _xmClient
            .fetchSubscribedAlbums()
            .catchError((_) => const <PlaylistSummary>[]),
      ]);
      if (!ref.mounted || token != _ximalayaToken) return;

      final history = results[0] as List<XimalayaCloudHistoryEntry>;
      final subs = results[1] as List<PlaylistSummary>;

      final nextHistory = history.isNotEmpty
          ? history
          : state.ximalayaCloudHistory;
      final nextSubs = subs.isNotEmpty ? subs : state.ximalayaSubscribedAlbums;

      state = state.copyWith(
        ximalayaCloudHistory: List.unmodifiable(nextHistory),
        ximalayaSubscribedAlbums: List.unmodifiable(nextSubs),
        isSyncingXimalaya: false,
        lastSyncedAtMs: DateTime.now().millisecondsSinceEpoch,
      );

      if (nextHistory.isNotEmpty) {
        ref
            .read(listeningProgressProvider.notifier)
            .mergeCloudHistory(nextHistory);
      }

      if (adoptLatestIfIdle && nextHistory.isNotEmpty) {
        final head = nextHistory.first;
        ref
            .read(playerControllerProvider.notifier)
            .adoptCloudResumeCandidate(
              head.toTrack(),
              position: head.resumePosition,
              updatedAtMs: head.updatedAtMs,
            );
      }

      unawaited(_persistXimalaya(nextHistory, nextSubs));
    } finally {
      if (ref.mounted && token == _ximalayaToken && state.isSyncingXimalaya) {
        state = state.copyWith(isSyncingXimalaya: false);
      }
    }
  }

  Future<void> _persistNetease(
    List<NeteaseCloudHistoryEntry> songs,
    List<PlaylistSummary> cols,
    List<PlaylistSummary> playlists,
  ) async {
    try {
      await _prefs.setString(
        _kNeSongsCache,
        jsonEncode([for (final e in songs.take(80)) e.toJson()]),
      );
      await _prefs.setString(
        _kNeColsCache,
        jsonEncode([for (final c in cols.take(24)) c.toJson()]),
      );
      await _prefs.setString(
        _kNePlaylistsCache,
        jsonEncode([for (final p in playlists.take(60)) p.toJson()]),
      );
    } on Object {
      // Best-effort cache write.
    }
  }

  Future<void> _persistXimalaya(
    List<XimalayaCloudHistoryEntry> history,
    List<PlaylistSummary> subs,
  ) async {
    try {
      await _prefs.setString(
        _kXmHistoryCache,
        jsonEncode([for (final h in history.take(60)) h.toJson()]),
      );
      await _prefs.setString(
        _kXmSubsCache,
        jsonEncode([for (final s in subs.take(60)) s.toJson()]),
      );
    } on Object {
      // Best-effort cache write.
    }
  }

  static List<NeteaseCloudHistoryEntry> _decodeNeSongs(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(NeteaseCloudHistoryEntry.fromJson)
          .where((e) => e.track.id > 0)
          .toList(growable: false);
    } on Object {
      return const [];
    }
  }

  static List<XimalayaCloudHistoryEntry> _decodeXmHistory(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(XimalayaCloudHistoryEntry.fromJson)
          .where((e) => e.trackId > 0)
          .toList(growable: false);
    } on Object {
      return const [];
    }
  }

  static List<PlaylistSummary> _decodePlaylists(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(PlaylistSummary.fromCacheJson)
          .where((e) => e.id > 0)
          .toList(growable: false);
    } on Object {
      return const [];
    }
  }
}
