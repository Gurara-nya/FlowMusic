import 'dart:convert';
import 'dart:io';

import 'package:flowmusic/app.dart';
import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/playback_output.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/providers/netease_client.dart';
import 'package:flowmusic/core/providers/ximalaya_client.dart';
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

const sampleSpokenTracks = <Track>[
  Track(
    id: 8001,
    name: '第一章 科学边界',
    artists: [ArtistRef(id: 81, name: '有声剧场')],
    album: AlbumRef(
      id: 9001,
      name: '深空纪元有声剧',
      platform: MusicPlatformId.ximalaya,
    ),
    durationMs: 1860000,
    platform: MusicPlatformId.ximalaya,
    orderNo: 1,
    headSkipSec: 18,
    intro: '<p>第一集节目简介：探索深空信号。</p><p>[01:30] 信号捕捉实录</p><p>适合夜间收听。</p>',
  ),
  Track(
    id: 8002,
    name: '第二章 射手与农场主',
    artists: [ArtistRef(id: 81, name: '有声剧场')],
    album: AlbumRef(
      id: 9001,
      name: '深空纪元有声剧',
      platform: MusicPlatformId.ximalaya,
    ),
    durationMs: 2140000,
    platform: MusicPlatformId.ximalaya,
    orderNo: 2,
    intro: '第二集节目简介：物理学前沿假说。',
  ),
  Track(
    id: 8003,
    name: '第三章 宇宙闪烁（VIP）',
    artists: [ArtistRef(id: 81, name: '有声剧场')],
    album: AlbumRef(
      id: 9001,
      name: '深空纪元有声剧',
      platform: MusicPlatformId.ximalaya,
    ),
    durationMs: 2400000,
    platform: MusicPlatformId.ximalaya,
    orderNo: 3,
    isPaid: true,
    isFree: false,
    isVipFree: true,
    isAuthorized: false,
  ),
];

const sampleSpokenAnchors = <AnchorSummary>[
  AnchorSummary(
    uid: 81,
    nickname: '有声剧场',
    description:
        '专注硬科幻与历史长篇多人有声剧制作。\n曾获年度最佳演播团队，累计出品多部现象级科幻广播剧与人文纪实节目。\n每周三、周六晚准时更新。',
    followersCount: 685000,
    tracksCount: 312,
    albumsCount: 6,
    isVerified: true,
    anchorGrade: 13,
  ),
];

const sampleSpokenAlbums = <PlaylistSummary>[
  PlaylistSummary(
    id: 9001,
    name: '深空纪元有声剧',
    trackCount: 75,
    playCount: 9500000,
    creatorName: '有声剧场',
    description: '多人精品科幻有声剧。',
    isFinished: false,
    isPaid: true,
    isVip: true,
    isAlbum: true,
    platform: MusicPlatformId.ximalaya,
  ),
  PlaylistSummary(
    id: 9002,
    name: '晚间历史漫谈',
    trackCount: 42,
    playCount: 4100000,
    creatorName: '文史电台',
    description: '轻松聊透历史脉络。',
    isFinished: true,
    isPaid: false,
    isVip: false,
    isAlbum: true,
    platform: MusicPlatformId.ximalaya,
  ),
];

const sampleSimilarSpokenAlbum = PlaylistSummary(
  id: 9003,
  name: '群星往事多人剧',
  trackCount: 58,
  playCount: 6200000,
  creatorName: '星云社',
  description: '硬科幻完本免费多人剧。',
  isFinished: true,
  isPaid: false,
  isVip: false,
  isAlbum: true,
  platform: MusicPlatformId.ximalaya,
);

/// Deterministic offline Ximalaya provider for widget and JumpWatch tests.
class FakeXimalayaClient extends XimalayaClient {
  FakeXimalayaClient({
    super.initialCookie,
    this.cloudHistory = const [],
  });

  /// 1x1 transparent PNG for deterministic offline QR sheet tests.
  static final Uint8List tinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Z0eQAAAAASUVORK5CYII=',
  );

  bool lockVipTracks = true;
  final Set<int> cloudSubscribedIds = {9002};
  List<XimalayaCloudHistoryEntry> cloudHistory;

  @override
  Future<XimalayaQrTicket> createQrLoginTicket() async =>
      XimalayaQrTicket(qrId: 'test-qr-id', pngBytes: tinyPng);

  @override
  Future<XimalayaQrPollResult> pollQrLoginStatus(String qrId) async =>
      const XimalayaQrPollResult(code: 32000, message: '等待扫码');

  @override
  Future<XimalayaAccountProfile?> fetchCurrentAccount() async {
    if (!hasLoginCookie) return null;
    return const XimalayaAccountProfile(
      uid: 7788,
      nickname: '流光听书人',
      isVip: true,
    );
  }

  @override
  Future<List<PlaylistSummary>> fetchSubscribedAlbums({
    int page = 1,
    int pageSize = 48,
  }) async => sampleSpokenAlbums
      .where((a) => cloudSubscribedIds.contains(a.id))
      .toList();

  @override
  Future<bool> setAlbumSubscription(
    int albumId, {
    required bool subscribe,
  }) async {
    if (!hasLoginCookie) return false;
    if (subscribe) {
      cloudSubscribedIds.add(albumId);
    } else {
      cloudSubscribedIds.remove(albumId);
    }
    return true;
  }

  @override
  Future<List<XimalayaCloudHistoryEntry>> fetchCloudPlayHistory({
    int page = 1,
    int pageSize = 50,
  }) async => hasLoginCookie ? cloudHistory : const [];

  @override
  Future<bool> reportCloudPlayProgress({
    required int trackId,
    required int albumId,
    required int breakSecond,
    required int durationSeconds,
    required int playedSeconds,
    required int startedAtMs,
  }) async => true;

  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylists({
    int limit = 18,
  }) => fetchRecommendedPlaylistsPage(limit: limit, page: 1);

  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylistsPage({
    int limit = 18,
    int page = 1,
  }) async {
    if (page % 2 == 0) {
      return [sampleSimilarSpokenAlbum, ...sampleSpokenAlbums.reversed]
          .take(limit)
          .toList();
    }
    return sampleSpokenAlbums.take(limit).toList();
  }

  @override
  Future<List<XimalayaHomeChannelSection>> fetchHomeCuratedChannels() async =>
      const [
        XimalayaHomeChannelSection(
          title: '有声书精选',
          categoryName: '有声书',
          categoryId: 3,
          albums: sampleSpokenAlbums,
        ),
        XimalayaHomeChannelSection(
          title: '历史精选',
          categoryName: '历史',
          categoryId: 9,
          albums: [sampleSimilarSpokenAlbum],
        ),
      ];

  @override
  Future<List<Track>> fetchRecommendedSongs({int limit = 24}) async =>
      sampleSpokenTracks.take(limit).toList();

  @override
  Future<List<Track>> fetchDailyRecommendedSongs() async => sampleSpokenTracks;

  @override
  Future<List<PlaylistSummary>> fetchToplists() async => [
    for (final a in sampleSpokenAlbums)
      PlaylistSummary(
        id: a.id + 500,
        name: '${a.name} · 飙升榜',
        trackCount: a.trackCount,
        creatorName: a.creatorName,
        isChart: true,
        isAlbum: true,
        platform: MusicPlatformId.ximalaya,
      ),
  ];

  @override
  Future<List<PlaylistSummary>> fetchRankCluster(
    String clusterCode, {
    String categoryCode = 'all',
    int limit = 24,
  }) async {
    if (categoryCode == 'youshengshu') {
      return const [sampleSimilarSpokenAlbum];
    }
    return fetchToplists();
  }

  @override
  Future<List<String>> fetchHotSearchKeywords() =>
      fetchHotSearchKeywordsForCategory('全部');

  @override
  Future<List<String>> fetchHotSearchKeywordsForCategory(
    String category,
  ) async {
    if (category == '有声书') {
      return const ['深空纪元', '诡秘之主', '科幻有声书'];
    }
    return const [
      '深空纪元',
      '历史漫谈',
      '科幻有声书',
      '相声精选',
    ];
  }

  @override
  Future<XimalayaCategoryMetadata?> fetchCategoryMetadata(
    String category, {
    String subcategoryCode = '',
  }) async {
    if (category == '全部') return null;
    return XimalayaCategoryMetadata(
      categoryId: 3,
      pinyin: 'youshengshu',
      displayName: category,
      subcategoryCode: subcategoryCode,
      subcategories: const [
        XimalayaSubcategory(code: 'reci232', displayName: '悬疑'),
        XimalayaSubcategory(code: 'wenxue', displayName: '文学'),
      ],
      filterGroups: const [
        XimalayaFilterGroup(
          id: 131,
          name: '是否完本',
          options: [
            XimalayaMetaOption(
              groupId: 131,
              groupName: '是否完本',
              id: 2560,
              displayName: '已完本',
            ),
            XimalayaMetaOption(
              groupId: 131,
              groupName: '是否完本',
              id: 2559,
              displayName: '连载中',
            ),
          ],
        ),
        XimalayaFilterGroup(
          id: 132,
          name: '是否付费',
          options: [
            XimalayaMetaOption(
              groupId: 132,
              groupName: '是否付费',
              id: 2722,
              displayName: '免费',
            ),
            XimalayaMetaOption(
              groupId: 132,
              groupName: '是否付费',
              id: 2721,
              displayName: '付费',
            ),
          ],
        ),
        XimalayaFilterGroup(
          id: 272,
          name: '播讲形式',
          options: [
            XimalayaMetaOption(
              groupId: 272,
              groupName: '播讲形式',
              id: 4363,
              displayName: '多人播',
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<XimalayaCategoryPage> fetchFilteredCategoryPage({
    required String category,
    String subcategoryCode = '',
    Map<int, int> metaSelections = const {},
    int sort = 1,
    int page = 1,
    int pageSize = 24,
  }) async {
    var pool = <PlaylistSummary>[
      ...sampleSpokenAlbums,
      sampleSimilarSpokenAlbum,
    ];
    if (metaSelections[131] == 2560) {
      pool = pool.where((a) => a.isFinished == true).toList();
    }
    if (metaSelections[132] == 2722) {
      pool = pool.where((a) => !a.isPaid && !a.isVip).toList();
    }
    if (subcategoryCode == 'reci232') {
      pool = [sampleSimilarSpokenAlbum];
    }
    if (sort == 2) {
      pool = pool.reversed.toList();
    }
    if (page == 2) {
      return XimalayaCategoryPage(
        albums: const [
          PlaylistSummary(
            id: 9004,
            name: '第二页精选有声书',
            trackCount: 30,
            creatorName: '流光演播室',
            isFinished: true,
            isAlbum: true,
            platform: MusicPlatformId.ximalaya,
          ),
        ],
        total: 30,
        page: 2,
        pageSize: pageSize,
      );
    }
    return XimalayaCategoryPage(
      albums: pool,
      total: category == '有声书' && metaSelections.isEmpty && subcategoryCode.isEmpty
          ? 30
          : pool.length,
      page: page,
      pageSize: pageSize,
    );
  }

  @override
  Future<List<PlaylistSummary>> fetchCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
  }) async => sampleSpokenAlbums;

  @override
  Future<List<PlaylistSummary>> fetchSortedCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
    int sort = 1,
  }) async => sort == 2 ? sampleSpokenAlbums.reversed.toList() : sampleSpokenAlbums;

  @override
  Future<SearchSuggestBundle> fetchSearchSuggestions(String keyword) async =>
      SearchSuggestBundle(
        albums: [sampleSpokenAlbums.first],
        keywords: ['${keyword.trim()}广播剧', '${keyword.trim()}全集'],
      );

  @override
  Future<AnchorDetailData?> fetchAnchorDetail(int anchorUid) async =>
      AnchorDetailData(
        profile: sampleSpokenAnchors.first,
        albums: sampleSpokenAlbums,
        tracks: sampleSpokenTracks,
      );

  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) => searchAdvanced(keyword, limit: limit, offset: offset);

  @override
  Future<SearchResultBundle> searchAdvanced(
    String keyword, {
    int limit = 30,
    int offset = 0,
    XimalayaSearchFilter filter = const XimalayaSearchFilter(),
  }) async {
    var playlists = [...sampleSpokenAlbums];
    if (filter.freeOnly) {
      playlists = playlists.where((a) => !a.isPaid && !a.isVip).toList();
    }
    if (filter.finishedOnly) {
      playlists = playlists.where((a) => a.isFinished == true).toList();
    }
    var tracks = [...sampleSpokenTracks];
    if (filter.freeOnly) {
      tracks = tracks.where((t) => !t.isPaid || t.isFree).toList();
    }
    return SearchResultBundle(
      playlists: playlists,
      tracks: tracks,
      anchors: sampleSpokenAnchors,
      albums: [
        for (final a in playlists)
          AlbumRef(
            id: a.id,
            name: a.name,
            artistName: a.creatorName,
            size: a.trackCount,
            platform: MusicPlatformId.ximalaya,
          ),
      ],
    );
  }

  @override
  Future<List<PlaylistSummary>> fetchSimilarAlbums(
    int albumId, {
    required String title,
    List<String> tags = const [],
    String? categoryTitle,
    int limit = 10,
  }) async => const [sampleSimilarSpokenAlbum];

  @override
  Future<CollectionDetailData> fetchAlbumPage(
    int albumId, {
    int page = 1,
    int pageSize = 30,
    bool ascending = true,
  }) async {
    const total = 75;
    final startIdx = (page - 1) * pageSize;
    final count = (total - startIdx).clamp(0, pageSize);
    final tracks = <Track>[
      for (var i = 0; i < count; i++)
        () {
          final order = ascending
              ? (startIdx + i + 1)
              : (total - (startIdx + i));
          final vip = order > 20;
          return Track(
            id: albumId * 1000 + order,
            name: '第 $order 集 · 星海航程',
            artists: const [ArtistRef(id: 81, name: '有声剧场')],
            album: AlbumRef(
              id: albumId,
              name: '深空纪元有声剧',
              platform: MusicPlatformId.ximalaya,
            ),
            durationMs: 1800000,
            platform: MusicPlatformId.ximalaya,
            orderNo: order,
            isPaid: vip,
            isFree: !vip,
            isVipFree: vip,
            isAuthorized: !vip || hasLoginCookie,
            intro: '第 $order 集纯文本简介：浩瀚星海中的电波纪事。',
          );
        }(),
    ];
    return CollectionDetailData(
      id: albumId,
      title: '深空纪元有声剧',
      subtitle: '有声剧场 · 共 $total 集 · 950万播放 · 连载中',
      description:
          '多人精品科幻有声剧，讲述人类文明第一次接收到来自半人马座深空电波后的星际远征与哲学抉择。\n全剧采用全景声电影级拟音与原创交响配乐制作，数十位配音演员联袂献声。',
      outline: '第一卷：寂静岭监听站\n第二卷：深空舰队启航\n第三卷：群星归途',
      produceTeam: '流光声音实验室 · 星海制片组',
      playCount: 9500000,
      subscribeCount: 128000,
      isFinished: false,
      tags: const ['科幻', '多人有声剧', '全景声'],
      anchor: sampleSpokenAnchors.first,
      relatedAlbums: [sampleSpokenAlbums.last],
      tracks: tracks,
      isAlbum: true,
      platform: MusicPlatformId.ximalaya,
      totalTrackCount: total,
      pageNum: page,
      pageSize: pageSize,
      ascending: ascending,
      isSubscribed: hasLoginCookie ? cloudSubscribedIds.contains(albumId) : null,
    );
  }

  @override
  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  }) async {
    if (lockVipTracks &&
        track.isPaid &&
        !track.isFree &&
        !hasLoginCookie) {
      return SongStreamInfo(
        url: '',
        quality: preferredQuality,
        isLocked: true,
        lockReason: '该分集为 VIP/付费内容，请先登录喜马拉雅账号',
      );
    }
    final badge = switch (preferredQuality) {
      AudioQualityLevel.standard => '标准 32k',
      AudioQualityLevel.higher => '较高 64k',
      _ => '高清 128k',
    };
    return SongStreamInfo(
      url: 'https://stream.flowmusic.invalid/xm/${track.id}.m4a',
      quality: switch (preferredQuality) {
        AudioQualityLevel.standard => AudioQualityLevel.standard,
        AudioQualityLevel.higher => AudioQualityLevel.higher,
        _ => AudioQualityLevel.exhigh,
      },
      bitrate: 128000,
      format: 'm4a',
      customBadge: badge,
    );
  }

  @override
  Future<ParsedLyrics> fetchLyrics(
    Track track, {
    bool preferAmllTtml = true,
  }) async => LyricsParser.parsePlainIntro(
    track.intro ?? '本期节目纯文本简介：探索深空电波与人文故事。',
  );

  @override
  Future<List<SongComment>> fetchHotComments(
    int songId, {
    int limit = 25,
  }) async => const [
    SongComment(
      id: 91,
      content: '演播太有代入感了，原生播放器丝滑无缝！',
      userName: '星空听友',
      likedCount: 256,
      timeText: '2026-12-27',
      replyCount: 2,
      replies: [
        SongComment(
          id: 9101,
          content: '配乐和人声空间感绝了！',
          userName: '红岸观察员',
          likedCount: 42,
          timeText: '2026-12-27',
        ),
        SongComment(
          id: 9102,
          content: '戴耳机听深空信号那段起鸡皮疙瘩。',
          userName: '夜航船长',
          likedCount: 19,
          timeText: '2026-12-27',
        ),
      ],
    ),
  ];
}

/// Deterministic in-memory NetEase provider so widget & JumpWatch tests exercise
/// rich UI states without real HTTP sockets or network images.
class FakeNeteaseClient extends NeteaseClient {
  FakeNeteaseClient({super.initialCookie});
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
    XimalayaClient? ximalayaClient,
    Map<String, Object>? extraPrefs,
    ReleaseFeed? updates,
    PlaybackOutput Function()? outputFactory,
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
      ...?extraPrefs,
    });
    final prefs = await SharedPreferences.getInstance();

    final state = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (updates != null) releaseFeedProvider.overrideWithValue(updates),
        neteaseClientProvider.overrideWithValue(client ?? FakeNeteaseClient()),
        ximalayaClientProvider.overrideWithValue(
          ximalayaClient ?? FakeXimalayaClient(),
        ),
        audioEngineEnabledProvider.overrideWithValue(outputFactory != null),
        if (outputFactory != null)
          playbackOutputFactoryProvider.overrideWithValue(outputFactory),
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
