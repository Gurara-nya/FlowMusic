import 'dart:convert';
import 'dart:io';

import 'package:flowmusic/app.dart';
import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/providers/netease_client.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/core/update/release_feed.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/theme_data.dart' show systemFontOf;
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/jumps.dart';

/// Loads real Latin metrics from Flutter's Roboto cache and gives missing CJK
/// glyphs a full em-square advance so layout & JumpWatch match real devices.
Future<void> loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? r'G:\dev\flutter';
  final font = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
  ).readAsBytesSync();
  final data = ByteData.sublistView(font);
  final tables = {
    for (var at = 12; at < 12 + data.getUint16(4) * 16; at += 16)
      String.fromCharCodes(font, at, at + 4): data.getUint32(at + 8),
  };
  data.setUint16(tables['hmtx']!, data.getUint16(tables['head']! + 18));
  for (final family in {
    for (final platform in TargetPlatform.values) systemFontOf(platform).family,
  }) {
    await (FontLoader(family)..addFont(Future.value(data))).load();
  }
}

const sampleTracks = <Track>[
  Track(
    id: 101,
    name: '流光序曲',
    artists: [ArtistRef(id: 1, name: '星河乐团')],
    album: AlbumRef(id: 10, name: '棱镜之夜'),
    durationMs: 224000,
  ),
  Track(
    id: 102,
    name: '玻璃海面',
    artists: [ArtistRef(id: 2, name: '白昼梦')],
    album: AlbumRef(id: 11, name: '折射与潮汐'),
    durationMs: 198000,
  ),
  Track(
    id: 103,
    name: '子夜回响',
    artists: [ArtistRef(id: 3, name: '深蓝信号')],
    album: AlbumRef(id: 12, name: '远航纪事'),
    durationMs: 246000,
    fee: 1,
  ),
  Track(
    id: 104,
    name: '晨雾漫游',
    artists: [ArtistRef(id: 1, name: '星河乐团')],
    album: AlbumRef(id: 10, name: '棱镜之夜'),
    durationMs: 212000,
  ),
  Track(
    id: 105,
    name: '琥珀光束',
    artists: [ArtistRef(id: 4, name: '浮游岛')],
    album: AlbumRef(id: 13, name: '微光采样'),
    durationMs: 185000,
  ),
  Track(
    id: 106,
    name: '无尽地平线',
    artists: [ArtistRef(id: 2, name: '白昼梦')],
    album: AlbumRef(id: 11, name: '折射与潮汐'),
    durationMs: 260000,
  ),
];

const samplePlaylists = <PlaylistSummary>[
  PlaylistSummary(
    id: 2001,
    name: '深夜光学氛围精选',
    trackCount: 28,
    playCount: 182000,
    creatorName: '流光编辑部',
    description: '适合深夜编码与沉思的器乐与合成器氛围曲目。',
  ),
  PlaylistSummary(
    id: 2002,
    name: '独立电子与梦幻流行',
    trackCount: 36,
    playCount: 94500,
    creatorName: '棱镜电台',
    description: '通透律动与柔和人声交织。',
  ),
  PlaylistSummary(
    id: 2003,
    name: '城市雨夜爵士漫步',
    trackCount: 22,
    playCount: 64300,
    creatorName: '夜航船',
  ),
  PlaylistSummary(
    id: 2004,
    name: '后摇滚与星空长镜头',
    trackCount: 19,
    playCount: 120400,
    creatorName: '深空观测站',
  ),
];

const sampleToplists = <PlaylistSummary>[
  PlaylistSummary(
    id: 3001,
    name: '云音乐飙升榜',
    trackCount: 100,
    updateFrequency: '刚刚更新',
    isChart: true,
  ),
  PlaylistSummary(
    id: 3002,
    name: '云音乐新歌榜',
    trackCount: 100,
    updateFrequency: '每日更新',
    isChart: true,
  ),
  PlaylistSummary(
    id: 3003,
    name: '云音乐热歌榜',
    trackCount: 200,
    updateFrequency: '每周四更新',
    isChart: true,
  ),
];

/// Deterministic in-memory NetEase provider so widget & JumpWatch tests exercise
/// rich UI states without real HTTP sockets or network images.
class FakeNeteaseClient extends NeteaseClient {
  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylists({
    int limit = 18,
  }) async => samplePlaylists.take(limit).toList();

  @override
  Future<List<Track>> fetchRecommendedSongs({int limit = 24}) async =>
      sampleTracks.take(limit).toList();

  @override
  Future<List<Track>> fetchDailyRecommendedSongs() async => sampleTracks;

  @override
  Future<List<PlaylistSummary>> fetchToplists() async => sampleToplists;

  @override
  Future<List<String>> fetchHotSearchKeywords() async => const [
    '流光序曲',
    '棱镜之夜',
    '独立电子',
    '后摇滚',
    '深夜氛围',
  ];

  @override
  Future<List<PlaylistSummary>> fetchCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
  }) async => samplePlaylists;

  @override
  Future<List<PlaylistSummary>> fetchUserPlaylists(int uid) async =>
      samplePlaylists;

  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async => SearchResultBundle(
    tracks: sampleTracks,
    playlists: samplePlaylists,
    albums: [for (final t in sampleTracks.take(3)) t.album],
  );

  @override
  Future<CollectionDetailData> fetchPlaylistDetail(int playlistId) async {
    final matched = samplePlaylists
        .where((p) => p.id == playlistId)
        .firstOrNull;
    return CollectionDetailData(
      id: playlistId,
      title: matched?.name ?? '深夜光学氛围精选',
      subtitle: matched?.subtitle ?? '流光编辑部 · 6 首',
      description: matched?.description ?? '连续弹簧与液态玻璃验证歌单。',
      tracks: sampleTracks,
    );
  }

  @override
  Future<CollectionDetailData> fetchAlbumDetail(int albumId) async =>
      CollectionDetailData(
        id: albumId,
        title: '棱镜之夜',
        subtitle: '星河乐团 · 6 首',
        tracks: sampleTracks,
        isAlbum: true,
      );

  @override
  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  }) async => SongStreamInfo(
    url: 'https://stream.flowmusic.invalid/${track.id}.mp3',
    quality: preferredQuality,
    bitrate: 320000,
    format: 'mp3',
  );

  @override
  Future<ParsedLyrics> fetchLyrics(
    Track track, {
    bool preferAmllTtml = true,
  }) async {
    return LyricsParser.fromNeteasePayload(
      yrc:
          '[0,4000](0,1000,0)流(1000,1000,0)光(2000,2000,0)溢彩\n'
          '[4000,4500](4000,1500,0)穿(5500,1500,0)越(7000,1500,0)棱镜之夜\n'
          '[8500,5000](8500,2000,0)每(10500,1500,0)一(12000,1500,0)帧皆连续',
      tlyric:
          '[00:00.000]Flowing brilliance\n'
          '[00:04.000]Across the prism night\n'
          '[00:08.500]Every frame stays continuous',
    );
  }

  @override
  Future<List<SongComment>> fetchHotComments(
    int songId, {
    int limit = 25,
  }) async => const [
    SongComment(
      id: 1,
      content: '液态玻璃折射和流光背景融合得太丝滑了！',
      userName: '光学听众',
      likedCount: 512,
      timeText: '2026-12-26',
    ),
  ];
}

/// Drives FlowMusic frame-by-frame (16ms per frame) while inspecting every
/// RenderObject through PaperBase's `JumpWatch` discontinuity detector.
class FlowTestApp {
  FlowTestApp._(this.tester, this.state);

  final WidgetTester tester;
  final ProviderContainer state;
  final _watch = JumpWatch();

  /// Every single-frame position/size/appearance jump detected since `forget()`.
  final jumps = <String>[];

  static const wide = Size(1280, 828);
  static const phone = Size(416, 828);
  static const landscapePhone = Size(852, 393);
  static const frame = Duration(milliseconds: 16);

  static Future<FlowTestApp> open(
    WidgetTester tester, {
    Size size = wide,
    TargetPlatform platform = TargetPlatform.windows,
    bool withInitialTrack = true,
    NeteaseClient? client,
    ReleaseFeed? updates,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    tester.view
      ..devicePixelRatio = 1.0
      ..physicalSize = size;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      if (withInitialTrack)
        'flow_local_recent_tracks_v1': jsonEncode([
          for (final t in sampleTracks.take(3)) t.toJson(),
        ]),
    });
    final prefs = await SharedPreferences.getInstance();

    final state = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (updates != null) releaseFeedProvider.overrideWithValue(updates),
        neteaseClientProvider.overrideWithValue(client ?? FakeNeteaseClient()),
        audioEngineEnabledProvider.overrideWithValue(false),
      ],
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: state, child: const FlowMusicApp()),
    );

    final app = FlowTestApp._(tester, state);
    await app.run(1400);
    app.forget();
    return app;
  }

  /// Steps forward by [milliseconds] at 16ms frame intervals, checking every
  /// frame with `JumpWatch`.
  Future<void> run(int milliseconds) async {
    for (var at = 0; at < milliseconds; at += frame.inMilliseconds) {
      await tester.pump(frame);
      for (final line in _look()) {
        jumps.add('$at ms: $line');
      }
    }
  }

  List<String> _look() =>
      _watch.look(RendererBinding.instance.renderViews.first, 16);

  /// Clears previous jump logs and settles baseline tracking on current screen.
  void forget() {
    _watch.reset();
    for (var i = 0; i < JumpWatch.settling; i++) {
      _look();
    }
    jumps.clear();
  }

  Future<void> go(FlowTab tab, [int milliseconds = 900]) async {
    state.read(flowTabProvider.notifier).select(tab);
    await run(milliseconds);
  }

  /// Continuously drags the window width to [width] by 8px per 16ms frame.
  Future<void> dragTo(double width) async {
    final height = tester.view.physicalSize.height;
    var at = tester.view.physicalSize.width;
    while (at != width) {
      at += (width - at).clamp(-8.0, 8.0);
      tester.view.physicalSize = Size(at, height);
      await run(frame.inMilliseconds);
    }
    await run(900);
  }

  /// Asserts zero single-frame UI jumps occurred during [what].
  void expectSmooth(String what) {
    final seen = [...jumps];
    forget();
    expect(seen, isEmpty, reason: what);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    debugDefaultTargetPlatformOverride = null;
  }
}
