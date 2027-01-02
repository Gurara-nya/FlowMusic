import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/routes.dart';
import '../../app/shell.dart';
import '../../core/library/saved_collections.dart';
import '../../core/models/music_models.dart';
import '../../core/player/listening_progress.dart';
import '../../core/player/player_controller.dart';
import '../../core/player/recent_history_sync.dart';
import '../../core/providers/ximalaya_client.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import '../../widgets/plate.dart';
import '../../widgets/expandable_text_card.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/track_menu.dart';
import '../detail/collection_detail_page.dart';
import '../explore/explore_page.dart';
import '../library/login_sheet.dart';
import '../platform/platform_hub_pages.dart';

// These endpoints have different cache and network latencies. The first
// usable shelf is allowed to paint before the other requests settle.
final dailyRecommendedSongsProvider =
    FutureProvider.family<List<Track>, MusicPlatformId>((ref, platform) {
      if (platform == MusicPlatformId.ximalaya) {
        ref.watch(
          appSettingsProvider.select((s) => s.ximalayaAccountProfile?.uid),
        );
      } else {
        ref.watch(appSettingsProvider.select((s) => s.accountProfile?.userId));
      }
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchDailyRecommendedSongs();
    });

final recommendedPlaylistsProvider =
    FutureProvider.family<List<PlaylistSummary>, MusicPlatformId>((
      ref,
      platform,
    ) {
      if (platform == MusicPlatformId.ximalaya) {
        ref.watch(
          appSettingsProvider.select((s) => s.ximalayaAccountProfile?.uid),
        );
      } else {
        ref.watch(appSettingsProvider.select((s) => s.accountProfile?.userId));
      }
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchRecommendedPlaylists(limit: 16);
    });

final officialToplistsProvider =
    FutureProvider.family<List<PlaylistSummary>, MusicPlatformId>((
      ref,
      platform,
    ) async {
      final result = await ref
          .watch(musicProviderByIdProvider(platform))
          .fetchToplists();
      return result.take(10).toList(growable: false);
    });

final xmGuessPlaylistsProvider =
    FutureProvider.family<List<PlaylistSummary>, int>((ref, page) {
      ref.watch(
        appSettingsProvider.select((s) => s.ximalayaAccountProfile?.uid),
      );
      return ref
          .watch(musicProviderByIdProvider(MusicPlatformId.ximalaya))
          .fetchRecommendedPlaylistsPage(limit: 16, page: page);
    });

final xmRankBoardProvider =
    FutureProvider.family<List<PlaylistSummary>, (String, String)>((
      ref,
      arg,
    ) async {
      final (clusterCode, categoryCode) = arg;
      final provider = ref.watch(
        musicProviderByIdProvider(MusicPlatformId.ximalaya),
      );
      if (provider is XimalayaClient) {
        final list = await provider.fetchRankCluster(
          clusterCode,
          categoryCode: categoryCode,
          limit: 12,
        );
        if (list.isNotEmpty) return list;
      }
      final fallback = await provider.fetchToplists();
      return fallback.take(12).toList(growable: false);
    });

final xmCuratedChannelsProvider =
    FutureProvider<List<XimalayaHomeChannelSection>>((ref) async {
      final provider = ref.watch(
        musicProviderByIdProvider(MusicPlatformId.ximalaya),
      );
      if (provider is XimalayaClient) {
        return provider.fetchHomeCuratedChannels();
      }
      return const [];
    });

/// Unified high-density daily workbench Home (`首页`) displaying:
/// ① Ximalaya Continue Listening horizontal breakpoint cards
/// ② NetEase Recent Plays high-density multi-column songs & recent playlists
/// ③ Quick-action capsules (Liked Music, Daily 30 Songs, Liked Audio, Daily Spoken)
/// ④ My Frequent Playlists & Subscribed Audiobooks shelf
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await Future.wait<void>([
        ref.read(recentHistorySyncProvider.notifier).syncAll(),
        ref
            .refresh(
              dailyRecommendedSongsProvider(MusicPlatformId.netease).future,
            )
            .then((_) {}),
        ref
            .refresh(
              recommendedPlaylistsProvider(MusicPlatformId.netease).future,
            )
            .then((_) {}),
        ref
            .refresh(
              dailyRecommendedSongsProvider(MusicPlatformId.ximalaya).future,
            )
            .then((_) {}),
        ref.refresh(xmGuessPlaylistsProvider(1).future).then((_) {}),
        if (ref.read(appSettingsProvider).isXimalayaLoggedIn)
          ref.refresh(ximalayaCloudHistoryProvider.future).then((_) {}),
      ]);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final playback = ref.watch(libraryPresentationProvider);
    final sync = ref.watch(recentHistorySyncProvider);
    final progress = ref.watch(listeningProgressProvider);
    final savedAll = ref.watch(savedCollectionsProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    final neDailyAsync = ref.watch(
      dailyRecommendedSongsProvider(MusicPlatformId.netease),
    );
    final neRecPlaylistsAsync = ref.watch(
      recommendedPlaylistsProvider(MusicPlatformId.netease),
    );
    final xmDailyAsync = ref.watch(
      dailyRecommendedSongsProvider(MusicPlatformId.ximalaya),
    );
    final xmRecAlbumsAsync = ref.watch(xmGuessPlaylistsProvider(1));
    final xmCloudLive = ref.watch(ximalayaCloudHistoryProvider).value;

    final effectiveXmCloud = (xmCloudLive != null && xmCloudLive.isNotEmpty)
        ? xmCloudLive
        : sync.ximalayaCloudHistory;
    final spokenTimeline = mergeSpokenHistory(
      cloud: effectiveXmCloud,
      localRecent: playback.recentFor(MusicPlatformId.ximalaya),
      progress: progress,
    );
    final xmResumeItems = latestPerAlbumHistory(spokenTimeline, limit: 12);

    final neRecentTracks = mergeNeteaseRecentTracks(
      cloud: sync.neteaseCloudSongs,
      localRecent: playback.recentFor(MusicPlatformId.netease),
      localTimestamps: playback.localPlayTimestamps,
      limit: 36,
    );
    final neDailySongs = neDailyAsync.value ?? const <Track>[];
    final xmDailyTracks = xmDailyAsync.value ?? const <Track>[];
    final displayNeTracks = () {
      if (neRecentTracks.isEmpty) return neDailySongs;
      if (neRecentTracks.length >= 6 || neDailySongs.isEmpty) {
        return neRecentTracks;
      }
      final seen = <Track>{...neRecentTracks};
      return <Track>[
        ...neRecentTracks,
        for (final s in neDailySongs)
          if (seen.add(s)) s,
      ];
    }();

    final neLiked = playback.likedFor(MusicPlatformId.netease);
    final xmLiked = playback.likedFor(MusicPlatformId.ximalaya);

    // Frequent playlists & recent collections for NetEase
    final neSavedAsSummaries = [
      for (final s in savedAll)
        if (s.platform == MusicPlatformId.netease)
          PlaylistSummary(
            id: s.id,
            name: s.title,
            coverUrl: s.coverUrl,
            creatorName: s.subtitle,
            isAlbum: s.kind == CollectionKind.album,
          ),
    ];
    final nePersonalPlaylists = _dedupeCollections([
      ...sync.neteaseRecentCollections,
      ...neSavedAsSummaries,
      ...sync.neteaseUserPlaylists,
    ]);

    // Subscribed & saved audiobooks for Ximalaya
    final xmSavedAsSummaries = [
      for (final s in savedAll)
        if (s.platform == MusicPlatformId.ximalaya)
          PlaylistSummary(
            id: s.id,
            name: s.title,
            coverUrl: s.coverUrl,
            creatorName: s.subtitle,
            isAlbum: true,
            platform: MusicPlatformId.ximalaya,
          ),
    ];
    final xmPersonalAlbums = _dedupeCollections([
      ...sync.ximalayaSubscribedAlbums,
      ...xmSavedAsSummaries,
    ]);

    final hPad = context.listInsets.margin;

    return MusicPage(
      title: '首页',
      hasSources: false,
      dualSearch: true,
      isLoading:
          sync.isSyncing ||
          neDailyAsync.isRefreshing ||
          neRecPlaylistsAsync.isRefreshing ||
          xmRecAlbumsAsync.isRefreshing,
      onRefresh: _refresh,
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.appBarInset + 4;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

          return RefreshScrollView(
            key: const ValueKey('home_shelves'),
            controller: _scrollController,
            padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
            semanticChildCount: 6,
            bounces: true,
            glyph: MusicGlyphs.musicNote,
            onRefresh: _refresh,
            sliver: SliverMainAxisGroup(
              slivers: [
                // Optional compact account connect strip when either account is not signed in
                if (!settings.isLoggedIn || !settings.isXimalayaLoggedIn)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 8),
                    sliver: SliverToBoxAdapter(
                      child: _CompactAccountConnectStrip(
                        neteaseLoggedIn: settings.isLoggedIn,
                        ximalayaLoggedIn: settings.isXimalayaLoggedIn,
                      ),
                    ),
                  ),

                // ① Ximalaya Continue Listening (or quick spoken shelf if no history yet)
                if (xmResumeItems.isNotEmpty) ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 9),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          const Expanded(
                            child: _ShelfHeading(title: '喜马拉雅 · 继续收听'),
                          ),
                          TonalButton(
                            key: const ValueKey('xm-resume-all'),
                            size: TonalButtonSize.compact,
                            label: '全部历史',
                            onPressed: () {
                              ref
                                  .read(ximalayaHubSectionProvider.notifier)
                                  .select(XimalayaHubSection.library);
                              ref
                                  .read(flowTabProvider.notifier)
                                  .select(FlowTab.ximalaya);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: ContinueListeningShelf(
                      items: xmResumeItems,
                      inset: hPad,
                    ),
                  ),
                ],

                // ② NetEase Recent Plays (high-density 3-row multi-column songs)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    xmResumeItems.isNotEmpty ? 16 : 6,
                    hPad,
                    8,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: _ShelfHeading(
                            title: neRecentTracks.isNotEmpty
                                ? '网易云 · 最近播放'
                                : (settings.isLoggedIn
                                      ? '网易云 · 每日歌曲推荐'
                                      : '网易云 · 热门新歌'),
                          ),
                        ),
                        TonalButton(
                          key: const ValueKey('ne-home-play-all'),
                          size: TonalButtonSize.compact,
                          glyph: MusicGlyphs.play,
                          label: '播放全部',
                          onPressed: displayNeTracks.isEmpty
                              ? null
                              : () => controller.playQueue(displayNeTracks),
                        ),
                        SpringReveal(
                          visible: neRecentTracks.isNotEmpty,
                          axis: Axis.horizontal,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: TonalButton(
                              key: const ValueKey('ne-recent-all'),
                              size: TonalButtonSize.compact,
                              label: '全部',
                              onPressed: () {
                                ref
                                    .read(neteaseHubSectionProvider.notifier)
                                    .select(NeteaseHubSection.library);
                                ref
                                    .read(flowTabProvider.notifier)
                                    .select(FlowTab.netease);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SpringSwap(
                    resizes: false,
                    child: displayNeTracks.isEmpty
                        ? _PendingSongs(
                            inset: hPad,
                            retry: neDailyAsync.hasError
                                ? () => ref.invalidate(
                                    dailyRecommendedSongsProvider(
                                      MusicPlatformId.netease,
                                    ),
                                  )
                                : null,
                          )
                        : HorizontalSongColumnsShelf(
                            tracks: displayNeTracks,
                            horizontalInset: hPad,
                          ),
                  ),
                ),

                // ③ My NetEase Playlists / Recent Collections (or curated playlists fallback)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 8),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: _ShelfHeading(
                            title: nePersonalPlaylists.isNotEmpty
                                ? '常听歌单与收藏'
                                : '甄选歌单',
                          ),
                        ),
                        TonalButton(
                          size: TonalButtonSize.compact,
                          label: '去网易云',
                          onPressed: () {
                            ref
                                .read(neteaseHubSectionProvider.notifier)
                                .select(
                                  nePersonalPlaylists.isNotEmpty
                                      ? NeteaseHubSection.library
                                      : NeteaseHubSection.featured,
                                );
                            ref
                                .read(flowTabProvider.notifier)
                                .select(FlowTab.netease);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: nePersonalPlaylists.isNotEmpty
                      ? PlaylistShelf(
                          items: nePersonalPlaylists.take(16).toList(),
                          inset: hPad,
                        )
                      : _PlaylistSection(
                          state: neRecPlaylistsAsync,
                          inset: hPad,
                          emptyText: '暂无歌单',
                          retry: () => ref.invalidate(
                            recommendedPlaylistsProvider(
                              MusicPlatformId.netease,
                            ),
                          ),
                        ),
                ),

                // ④ Quick-Access Action Capsules (horizontal strip — zero vertical reflow on resize!)
                SliverPadding(
                  padding: const EdgeInsets.only(top: 14, bottom: 2),
                  sliver: SliverToBoxAdapter(
                    child: _QuickAccessGrid(
                      inset: hPad,
                      neLiked: neLiked,
                      neDaily: neDailySongs,
                      xmLiked: xmLiked,
                      xmDaily: xmDailyTracks,
                      spokenHistory: spokenTimeline,
                      neLoggedIn: settings.isLoggedIn,
                    ),
                  ),
                ),

                // ⑤ Ximalaya Subscribed Bookshelf (or Featured Audiobooks fallback)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 10),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: _ShelfHeading(
                            title: xmPersonalAlbums.isNotEmpty
                                ? '喜马拉雅 · 我的订阅书架'
                                : '喜马拉雅 · 热门有声书',
                          ),
                        ),
                        TonalButton(
                          size: TonalButtonSize.compact,
                          label: xmPersonalAlbums.isNotEmpty ? '全部订阅' : '分类找书',
                          onPressed: () {
                            ref
                                .read(ximalayaHubSectionProvider.notifier)
                                .select(
                                  xmPersonalAlbums.isNotEmpty
                                      ? XimalayaHubSection.library
                                      : XimalayaHubSection.bookFinder,
                                );
                            ref
                                .read(flowTabProvider.notifier)
                                .select(FlowTab.ximalaya);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: xmPersonalAlbums.isNotEmpty
                      ? PlaylistShelf(
                          items: xmPersonalAlbums.take(16).toList(),
                          inset: hPad,
                        )
                      : _PlaylistSection(
                          state: xmRecAlbumsAsync,
                          inset: hPad,
                          emptyText: '暂无有声专辑',
                          retry: () =>
                              ref.invalidate(xmGuessPlaylistsProvider(1)),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static List<PlaylistSummary> _dedupeCollections(List<PlaylistSummary> items) {
    final seen = <String>{};
    final out = <PlaylistSummary>[];
    for (final p in items) {
      if (p.id <= 0) continue;
      if (seen.add('${p.platform.id}:${p.isAlbum}:${p.id}')) {
        out.add(p);
      }
    }
    return out;
  }
}

class _CompactAccountConnectStrip extends StatelessWidget {
  const _CompactAccountConnectStrip({
    required this.neteaseLoggedIn,
    required this.ximalayaLoggedIn,
  });

  final bool neteaseLoggedIn;
  final bool ximalayaLoggedIn;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.card.colorOf(cs),
        shape: AppShape.all(FlowRadius.row),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            GlyphIcon(MusicGlyphs.qrCode, size: 15, color: cs.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                !neteaseLoggedIn && !ximalayaLoggedIn
                    ? '同步云端最近播放与听书断点'
                    : (!neteaseLoggedIn ? '登录网易云同步最近播放' : '登录喜马拉雅同步听书进度'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context, emphasized: true),
              ),
            ),
            if (!neteaseLoggedIn) ...[
              const SizedBox(width: 6),
              TonalButton(
                key: const ValueKey('home-login-netease'),
                size: TonalButtonSize.compact,
                label: '网易云',
                onPressed: () => NeteaseLoginSheet.show(context),
              ),
            ],
            if (!ximalayaLoggedIn) ...[
              const SizedBox(width: 6),
              TonalButton(
                key: const ValueKey('home-login-ximalaya'),
                size: TonalButtonSize.compact,
                label: '喜马拉雅',
                onPressed: () => XimalayaLoginSheet.show(context),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickAccessGrid extends ConsumerWidget {
  const _QuickAccessGrid({
    required this.inset,
    required this.neLiked,
    required this.neDaily,
    required this.xmLiked,
    required this.xmDaily,
    required this.spokenHistory,
    required this.neLoggedIn,
  });

  final double inset;
  final List<Track> neLiked;
  final List<Track> neDaily;
  final List<Track> xmLiked;
  final List<Track> xmDaily;
  final List<SpokenHistoryItem> spokenHistory;
  final bool neLoggedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(playerControllerProvider.notifier);
    final cs = context.colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.35);
    final stripHeight = 42 + 20 * scale;
    const tileW = 216.0;

    final tiles = <Widget>[
      _QuickCapsuleTile(
        key: const ValueKey('quick-ne-liked'),
        width: tileW,
        title: '我喜欢的音乐',
        subtitle: neLiked.isNotEmpty ? '${neLiked.length} 首红心 · 一键播' : '查看红心收藏',
        glyph: MusicGlyphs.heartSolid,
        tint: const Color(0xFFE0485A),
        coverUrl: neLiked.firstOrNull?.resizedCover(256),
        onTap: () {
          if (neLiked.isNotEmpty) {
            controller.playQueue(neLiked);
          } else {
            ref
                .read(neteaseHubSectionProvider.notifier)
                .select(NeteaseHubSection.library);
            ref.read(flowTabProvider.notifier).select(FlowTab.netease);
          }
        },
        onOpenDetail: neLiked.isEmpty
            ? null
            : () => pushFlowPage(
                context,
                CollectionDetailPage(
                  initialTitle: '我喜欢的音乐',
                  initialCoverUrl: neLiked.firstOrNull?.coverUrl,
                  preloadedDetail: CollectionDetailData(
                    id: -1,
                    title: '我喜欢的音乐',
                    subtitle: '红心收藏 · ${neLiked.length} 首',
                    coverUrl: neLiked.firstOrNull?.coverUrl,
                    tracks: neLiked,
                  ),
                ),
              ),
      ),
      _QuickCapsuleTile(
        key: const ValueKey('quick-ne-daily'),
        width: tileW,
        title: neLoggedIn ? '每日推荐 30 首' : '今日热歌精选',
        subtitle: neDaily.isNotEmpty
            ? '${neDaily.first.artistNames} 等 ${neDaily.length} 首'
            : '点此发现新歌',
        glyph: MusicGlyphs.musicNote,
        tint: cs.primary,
        coverUrl: neDaily.firstOrNull?.resizedCover(256),
        onTap: () {
          if (neDaily.isNotEmpty) {
            controller.playQueue(neDaily);
          } else {
            ref
                .read(neteaseHubSectionProvider.notifier)
                .select(NeteaseHubSection.featured);
            ref.read(flowTabProvider.notifier).select(FlowTab.netease);
          }
        },
        onOpenDetail: neDaily.isEmpty
            ? null
            : () => pushFlowPage(
                context,
                CollectionDetailPage(
                  initialTitle: neLoggedIn ? '每日歌曲推荐' : '今日热歌精选',
                  initialCoverUrl: neDaily.firstOrNull?.coverUrl,
                  preloadedDetail: CollectionDetailData(
                    id: -3,
                    title: neLoggedIn ? '每日歌曲推荐' : '今日热歌精选',
                    subtitle: '精选曲目 · ${neDaily.length} 首',
                    coverUrl: neDaily.firstOrNull?.coverUrl,
                    tracks: neDaily,
                  ),
                ),
              ),
      ),
      _QuickCapsuleTile(
        key: const ValueKey('quick-xm-resume-latest'),
        width: tileW,
        title: spokenHistory.isNotEmpty ? '接着听上次有声书' : '喜马拉雅每日必听',
        subtitle: spokenHistory.isNotEmpty
            ? '${spokenHistory.first.track.album.name.isNotEmpty ? spokenHistory.first.track.album.name : spokenHistory.first.track.name} · ${spokenHistory.first.progressLabel}'
            : (xmDaily.isNotEmpty ? '${xmDaily.length} 集热门声音' : '去喜马拉雅选书'),
        glyph: MusicGlyphs.headphones,
        tint: const Color(0xFFE86A2C),
        coverUrl: spokenHistory.isNotEmpty
            ? spokenHistory.first.track.resizedCover(256)
            : xmDaily.firstOrNull?.resizedCover(256),
        onTap: () {
          if (spokenHistory.isNotEmpty) {
            final latest = spokenHistory.first;
            controller.resumeSpokenEpisode(
              latest.track,
              initialPosition: latest.resumePosition,
            );
          } else if (xmDaily.isNotEmpty) {
            controller.playQueue(xmDaily);
          } else {
            ref.read(flowTabProvider.notifier).select(FlowTab.ximalaya);
          }
        },
      ),
      _QuickCapsuleTile(
        key: const ValueKey('quick-xm-finder'),
        width: tileW,
        title: xmLiked.isNotEmpty ? '我喜欢的声音' : '多维分类找书',
        subtitle: xmLiked.isNotEmpty
            ? '${xmLiked.length} 集收藏节目 · 一键播'
            : '有声书 · 广播剧 · 相声历史',
        glyph: xmLiked.isNotEmpty
            ? MusicGlyphs.heartSolid
            : MusicGlyphs.explore,
        tint: const Color(0xFF4254B8),
        coverUrl: xmLiked.firstOrNull?.resizedCover(256),
        onTap: () {
          if (xmLiked.isNotEmpty) {
            controller.playQueue(xmLiked);
          } else {
            ref
                .read(ximalayaHubSectionProvider.notifier)
                .select(XimalayaHubSection.bookFinder);
            ref.read(flowTabProvider.notifier).select(FlowTab.ximalaya);
          }
        },
      ),
    ];

    return SizedBox(
      height: stripHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: inset),
        itemCount: tiles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, idx) => tiles[idx],
      ),
    );
  }
}

class _QuickCapsuleTile extends StatelessWidget {
  const _QuickCapsuleTile({
    super.key,
    required this.width,
    required this.title,
    required this.subtitle,
    required this.glyph,
    required this.tint,
    required this.onTap,
    this.coverUrl,
    this.onOpenDetail,
  });

  final double width;
  final String title;
  final String subtitle;
  final Glyph glyph;
  final Color tint;
  final String? coverUrl;
  final VoidCallback onTap;
  final VoidCallback? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SizedBox(
      width: width,
      child: LiftedPress(
        child: PressSurface(
          fill: SurfaceLevel.card.colorOf(cs),
          shape: AppShape.all(FlowRadius.row),
          onPressed: onTap,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Row(
              children: [
                ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(FlowRadius.thumbnail),
                  child: SizedBox.square(
                    dimension: 44,
                    child: (coverUrl != null && coverUrl!.isNotEmpty)
                        ? MusicArtwork.network(coverUrl!, width: 44, height: 44)
                        : ColoredBox(
                            color: tint.withValues(alpha: 0.16),
                            child: Center(
                              child: GlyphIcon(glyph, size: 20, color: tint),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (onOpenDetail != null)
                  PressSurface(
                    fill: Colors.transparent,
                    shape: AppShape.circle,
                    onPressed: onOpenDetail,
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(
                        child: GlyphIcon(
                          AppGlyphs.chevronForward,
                          size: 14,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable Featured & Rankings body mounted inside [NeteaseHubPage] (`推荐榜单`)
/// and [XimalayaHubPage] (`精选榜单`).
class PlatformFeaturedBody extends ConsumerStatefulWidget {
  const PlatformFeaturedBody({
    super.key,
    required this.platform,
    required this.topPad,
    required this.bottomPad,
    required this.onRefresh,
  });

  final MusicPlatformId platform;
  final double topPad;
  final double bottomPad;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<PlatformFeaturedBody> createState() =>
      _PlatformFeaturedBodyState();
}

class _PlatformFeaturedBodyState extends ConsumerState<PlatformFeaturedBody> {
  final _scrollController = ScrollController();
  String _selectedXmCluster = 'hotplay';
  String _selectedXmRankCategory = 'all';
  int _xmGuessPage = 1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final platform = widget.platform;
    final isSpoken = platform == MusicPlatformId.ximalaya;
    final songs = ref.watch(dailyRecommendedSongsProvider(platform));
    final lists = isSpoken
        ? ref.watch(xmGuessPlaylistsProvider(_xmGuessPage))
        : ref.watch(recommendedPlaylistsProvider(platform));
    final charts = isSpoken
        ? ref.watch(
            xmRankBoardProvider((_selectedXmCluster, _selectedXmRankCategory)),
          )
        : ref.watch(officialToplistsProvider(platform));
    final curatedChannels = isSpoken
        ? ref.watch(xmCuratedChannelsProvider)
        : null;
    final sync = ref.watch(recentHistorySyncProvider);
    final liveXmCloud = isSpoken
        ? ref.watch(ximalayaCloudHistoryProvider).value
        : null;
    final cloudHistory = isSpoken
        ? ((liveXmCloud != null && liveXmCloud.isNotEmpty)
              ? liveXmCloud
              : sync.ximalayaCloudHistory)
        : const <XimalayaCloudHistoryEntry>[];
    final resumeItems = isSpoken
        ? latestPerAlbumHistory(
            mergeSpokenHistory(
              cloud: cloudHistory,
              localRecent: ref
                  .watch(libraryPresentationProvider)
                  .recentFor(MusicPlatformId.ximalaya),
              progress: ref.watch(listeningProgressProvider),
            ),
            limit: 10,
          )
        : const <SpokenHistoryItem>[];

    final tracks = songs.value ?? const <Track>[];
    final toplists = charts.value ?? const <PlaylistSummary>[];
    final channelSections =
        curatedChannels?.value ?? const <XimalayaHomeChannelSection>[];
    final failed =
        !songs.hasValue &&
        !lists.hasValue &&
        !charts.hasValue &&
        songs.hasError &&
        lists.hasError &&
        charts.hasError;
    final loggedIn = ref.watch(
      appSettingsProvider.select((s) => s.isLoggedInFor(platform)),
    );
    final hPad = context.listInsets.margin;

    return SpringSwap(
      resizes: false,
      fadeThrough: true,
      child: failed
          ? Center(
              key: ValueKey('featured-error-${platform.id}'),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Text(
                      '推荐内容暂时无法加载',
                      textAlign: TextAlign.center,
                      style: AppTextStyle.subheadline.of(context),
                    ),
                    TonalButton(
                      label: '重试',
                      glyph: AppGlyphs.refresh,
                      onPressed: widget.onRefresh,
                    ),
                  ],
                ),
              ),
            )
          : RefreshScrollView(
              key: ValueKey('featured_shelves_${platform.id}'),
              controller: _scrollController,
              padding: EdgeInsets.only(
                top: widget.topPad,
                bottom: widget.bottomPad,
              ),
              semanticChildCount: 4,
              bounces: true,
              glyph: MusicGlyphs.musicNote,
              onRefresh: widget.onRefresh,
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 0),
                    sliver: SliverToBoxAdapter(
                      child: _FeaturedFlowingHeroCard(
                        songs: tracks,
                        loading: songs.isLoading && tracks.isEmpty,
                        isLoggedIn: loggedIn,
                        isSpoken: isSpoken,
                      ),
                    ),
                  ),
                  if (isSpoken && resumeItems.isNotEmpty) ...[
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 10),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            const Expanded(child: _ShelfHeading(title: '继续收听')),
                            TonalButton(
                              size: TonalButtonSize.compact,
                              label: '全部历史',
                              onPressed: () => ref
                                  .read(ximalayaHubSectionProvider.notifier)
                                  .select(XimalayaHubSection.library),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: ContinueListeningShelf(
                        items: resumeItems,
                        inset: hPad,
                      ),
                    ),
                  ],
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 17, hPad, 10),
                    sliver: SliverToBoxAdapter(
                      child: isSpoken
                          ? Row(
                              children: [
                                const Expanded(
                                  child: _ShelfHeading(title: '热门专辑'),
                                ),
                                TonalButton(
                                  key: const ValueKey('xm-guess-next'),
                                  size: TonalButtonSize.compact,
                                  glyph: MusicGlyphs.shuffle,
                                  label: '换一批',
                                  onPressed: () => setState(
                                    () =>
                                        _xmGuessPage = (_xmGuessPage % 4) + 1,
                                  ),
                                ),
                              ],
                            )
                          : const _ShelfHeading(title: '甄选歌单'),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _PlaylistSection(
                      state: lists,
                      shelfKey: isSpoken ? ('guess', _xmGuessPage) : null,
                      inset: hPad,
                      emptyText: isSpoken ? '暂无专辑' : '暂无歌单',
                      retry: () => isSpoken
                          ? ref.invalidate(xmGuessPlaylistsProvider(_xmGuessPage))
                          : ref.invalidate(recommendedPlaylistsProvider(platform)),
                    ),
                  ),
                  if (tracks.isNotEmpty || !songs.hasValue) ...[
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 7),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            Expanded(
                              child: _ShelfHeading(
                                title: isSpoken
                                    ? (loggedIn ? '每日精选声音' : '热门声音')
                                    : (loggedIn ? '每日歌曲推荐' : '热门新歌'),
                              ),
                            ),
                            TonalButton(
                              size: TonalButtonSize.compact,
                              glyph: MusicGlyphs.play,
                              label: '播放全部',
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => ref
                                        .read(playerControllerProvider.notifier)
                                        .playQueue(tracks),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SpringSwap(
                        resizes: false,
                        child: tracks.isEmpty
                            ? _PendingSongs(
                                inset: hPad,
                                retry: songs.hasError
                                    ? () => ref.invalidate(
                                        dailyRecommendedSongsProvider(platform),
                                      )
                                    : null,
                              )
                            : HorizontalSongColumnsShelf(
                                tracks: tracks,
                                horizontalInset: hPad,
                              ),
                      ),
                    ),
                  ],
                  if (toplists.isNotEmpty || !charts.hasValue) ...[
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 10),
                      sliver: SliverToBoxAdapter(
                        child: isSpoken
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 10,
                                children: [
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    alignment: WrapAlignment.spaceBetween,
                                    spacing: 12,
                                    runSpacing: 8,
                                    children: [
                                      const _ShelfHeading(title: '喜马拉雅排行榜'),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (final (code, label)
                                              in XimalayaClient.rankClusters)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 6,
                                              ),
                                              child: SpringChoicePill(
                                                key: ValueKey('xm-rank-$code'),
                                                label: label,
                                                compact: true,
                                                autoCenter: false,
                                                selected:
                                                    _selectedXmCluster == code,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 11,
                                                      vertical: 5,
                                                    ),
                                                onPressed: () => setState(
                                                  () =>
                                                      _selectedXmCluster = code,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  SizedBox(
                                    height:
                                        14 +
                                        MediaQuery.textScalerOf(
                                          context,
                                        ).scale(17),
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      physics: const BouncingScrollPhysics(),
                                      itemCount:
                                          XimalayaClient.rankCategories.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 6),
                                      itemBuilder: (context, idx) {
                                        final (catCode, catLabel) =
                                            XimalayaClient.rankCategories[idx];
                                        return SpringChoicePill(
                                          key: ValueKey('xm-rank-cat-$catCode'),
                                          label: catLabel,
                                          compact: true,
                                          selected:
                                              _selectedXmRankCategory ==
                                              catCode,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                            vertical: 4,
                                          ),
                                          onPressed: () => setState(
                                            () => _selectedXmRankCategory =
                                                catCode,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              )
                            : const _ShelfHeading(title: '官方排行榜'),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _PlaylistSection(
                        state: charts,
                        shelfKey: isSpoken
                            ? (
                                'rank',
                                _selectedXmCluster,
                                _selectedXmRankCategory,
                              )
                            : null,
                        inset: hPad,
                        emptyText: isSpoken ? '暂无榜单' : '暂无歌单',
                        retry: () => isSpoken
                            ? ref.invalidate(
                                xmRankBoardProvider((
                                  _selectedXmCluster,
                                  _selectedXmRankCategory,
                                )),
                              )
                            : ref.invalidate(officialToplistsProvider(platform)),
                      ),
                    ),
                  ],
                  if (isSpoken && channelSections.isNotEmpty)
                    for (final section in channelSections) ...[
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 10),
                        sliver: SliverToBoxAdapter(
                          child: Row(
                            children: [
                              Expanded(
                                child: _ShelfHeading(title: section.title),
                              ),
                              TonalButton(
                                key: ValueKey(
                                  'xm-channel-more-${section.categoryName}',
                                ),
                                size: TonalButtonSize.compact,
                                label: '更多',
                                onPressed: () {
                                  ref
                                      .read(
                                        exploreNavigationIntentProvider
                                            .notifier,
                                      )
                                      .openCategory(section.categoryName);
                                  ref
                                      .read(ximalayaHubSectionProvider.notifier)
                                      .select(XimalayaHubSection.bookFinder);
                                  ref
                                      .read(flowTabProvider.notifier)
                                      .select(FlowTab.ximalaya);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: PlaylistShelf(
                          items: section.albums,
                          inset: hPad,
                        ),
                      ),
                    ],
                ],
              ),
            ),
    );
  }
}

class _PlaylistSection extends StatefulWidget {
  const _PlaylistSection({
    required this.state,
    required this.inset,
    required this.retry,
    this.emptyText = '暂无歌单',
    this.shelfKey,
  });
  final AsyncValue<List<PlaylistSummary>> state;
  final double inset;
  final VoidCallback retry;
  final String emptyText;
  final Object? shelfKey;

  @override
  State<_PlaylistSection> createState() => _PlaylistSectionState();
}

class _PlaylistSectionState extends State<_PlaylistSection> {
  List<PlaylistSummary>? _retainedItems;
  Object? _retainedKey;

  @override
  void initState() {
    super.initState();
    _absorb();
  }

  @override
  void didUpdateWidget(covariant _PlaylistSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _absorb();
  }

  void _absorb() {
    if (widget.state.hasValue) {
      _retainedItems = widget.state.value;
      _retainedKey = widget.shelfKey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items =
        widget.state.value ?? _retainedItems ?? const <PlaylistSummary>[];
    final effectiveKey = widget.state.hasValue
        ? widget.shelfKey
        : _retainedKey;
    return PlaylistShelf(
      items: items,
      inset: widget.inset,
      contentKey: effectiveKey,
      placeholder: const _Placeholder(radius: FlowRadius.album),
      empty: widget.state.hasError && items.isEmpty
          ? Center(
              child: TonalButton(
                label: '重新加载',
                glyph: AppGlyphs.refresh,
                onPressed: widget.retry,
              ),
            )
          : widget.state.hasValue && items.isEmpty
          ? Center(child: Text(widget.emptyText))
          : null,
    );
  }
}

double _songsHeight(BuildContext context) =>
    math.max(168.0, MediaQuery.textScalerOf(context).scale(40) * 3 + 48);

class _PendingSongs extends StatelessWidget {
  const _PendingSongs({required this.inset, this.retry});
  final double inset;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _songsHeight(context),
    child: retry != null
        ? Center(
            child: TonalButton(
              label: '重新加载',
              glyph: AppGlyphs.refresh,
              onPressed: retry,
            ),
          )
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: inset + FlowGeometry.rowInset,
            ),
            child: Column(
              children: [
                for (final width in [.43, .55, .32])
                  Expanded(
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: FlowGeometry.thumb,
                          child: _Placeholder(radius: FlowRadius.thumbnail),
                        ),
                        const SizedBox(width: FlowGeometry.gap),
                        Expanded(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: width,
                            child: const SizedBox(
                              height: 10,
                              child: _Placeholder(radius: 5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.radius});
  final double radius;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.colorScheme.onSurface.withValues(alpha: .062),
      shape: AppShape.all(radius),
    ),
  );
}

class _ShelfHeading extends StatelessWidget {
  const _ShelfHeading({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => ChangingText(
    title,
    style: AppTextStyle.title3.of(context, emphasized: true),
  );
}

/// Compact horizontal resume shelf showing cloud + local Ximalaya breakpoints.
class ContinueListeningShelf extends ConsumerWidget {
  const ContinueListeningShelf({
    super.key,
    required this.items,
    required this.inset,
  });

  final List<SpokenHistoryItem> items;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(playerControllerProvider.notifier);
    final cs = context.colorScheme;
    final cardHeight = 44 + MediaQuery.textScalerOf(context).scale(42);

    return SizedBox(
      height: cardHeight,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: inset),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, idx) {
          final item = items[idx];
          final t = item.track;
          final cover = t.resizedCover(256);
          final ratio = item.completed ? 1.0 : item.ratio;
          return SizedBox(
            width: 268,
            child: LiftedPress(
              child: PressSurface(
                key: ValueKey('xm-home-resume-${t.id}'),
                fill: SurfaceLevel.card.colorOf(cs),
                shape: AppShape.all(FlowRadius.card),
                onPressed: () => controller.resumeSpokenEpisode(
                  t,
                  initialPosition: item.resumePosition,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(
                          FlowRadius.thumbnail,
                        ),
                        child: SizedBox.square(
                          dimension: 62,
                          child: (cover != null && cover.isNotEmpty)
                              ? MusicArtwork.network(
                                  cover,
                                  width: 62,
                                  height: 62,
                                )
                              : ColoredBox(
                                  color: cs.primary.withValues(alpha: 0.16),
                                  child: Center(
                                    child: GlyphIcon(
                                      MusicGlyphs.volume,
                                      size: 24,
                                      color: cs.primary,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.album.name.isNotEmpty ? t.album.name : t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.fromCloud && item.periodLabel != null
                                        ? '${item.periodLabel} · ${item.progressLabel}'
                                        : item.progressLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.caption2
                                        .of(context, emphasized: true)
                                        .copyWith(color: cs.primary),
                                  ),
                                ),
                              ],
                            ),
                            if (ratio > 0) ...[
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: SizedBox(
                                  height: 2.5,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ColoredBox(
                                        color: cs.onSurface.withValues(
                                          alpha: 0.10,
                                        ),
                                      ),
                                      FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: ratio.clamp(0.03, 1.0),
                                        child: ColoredBox(color: cs.primary),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (t.album.id > 0) ...[
                        const SizedBox(width: 4),
                        PressSurface(
                          fill: Colors.transparent,
                          shape: AppShape.circle,
                          onPressed: () =>
                              CollectionDetailPage.openAlbum(context, t.album),
                          child: SizedBox(
                            width: 30,
                            height: 30,
                            child: Center(
                              child: GlyphIcon(
                                AppGlyphs.chevronForward,
                                size: 15,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FeaturedFlowingHeroCard extends ConsumerStatefulWidget {
  const _FeaturedFlowingHeroCard({
    required this.songs,
    required this.loading,
    required this.isLoggedIn,
    this.isSpoken = false,
  });

  final List<Track> songs;
  final bool isLoggedIn, loading, isSpoken;

  @override
  ConsumerState<_FeaturedFlowingHeroCard> createState() =>
      _FeaturedFlowingHeroCardState();
}

class _FeaturedFlowingHeroCardState
    extends ConsumerState<_FeaturedFlowingHeroCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  );

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active =
        ref.watch(playerControllerProvider.select((s) => s.isPlaying)) &&
        !MediaQuery.disableAnimationsOf(context);
    if (active != _sheen.isAnimating) {
      if (active) {
        _sheen.repeat();
      } else {
        _sheen.stop();
      }
    }
    final firstSong = widget.songs.firstOrNull;
    final theme = context.colorScheme;
    final primary = theme.primary;
    final ink = theme.onSurface;
    final base = theme.brightness == Brightness.dark
        ? const Color(0xFF23262C)
        : theme.surfaceContainer;

    return LiftedPress(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _RadioTint(_sheen, base, primary, ink),
              ),
            ),
          ),
          PressSurface(
            fill: Colors.transparent,
            shape: AppShape.all(FlowRadius.card),
            inkColor: const Color(0x45FFFFFF),
            onPressed: widget.songs.isEmpty
                ? null
                : () {
                    ref
                        .read(playerControllerProvider.notifier)
                        .playQueue(widget.songs);
                  },
            child: LayoutBuilder(
              builder: (context, box) {
                final spread = Curves.easeInOut.transform(
                  ((box.maxWidth - 435) / 255).clamp(0.0, 1.0),
                );
                final side = math.min(110.0 + 10 * spread, box.maxWidth * .268);
                final scale = MediaQuery.textScalerOf(context).scale(1);
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                GlyphIcon(
                                  widget.isSpoken
                                      ? MusicGlyphs.volume
                                      : MusicGlyphs.musicNote,
                                  size: 16,
                                  color: ink,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    widget.isSpoken
                                        ? (widget.isLoggedIn
                                              ? '有声随心听'
                                              : '流光听书精选')
                                        : (widget.isLoggedIn
                                              ? '每日 6:00 更新'
                                              : '流光精选'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink.withValues(alpha: .88),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: math.max(10.0, 18 / scale)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                widget.isSpoken
                                    ? (widget.isLoggedIn ? '每日必听' : '热门必听')
                                    : (widget.isLoggedIn ? '今日推荐' : '今日热歌'),
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 27 + 4 * spread,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            ChangingText(
                              firstSong != null
                                  ? '${firstSong.artistNames} 等 ${widget.songs.length} ${widget.isSpoken ? "集" : "首"}'
                                  : (widget.loading
                                        ? (widget.isSpoken
                                              ? '正在获取节目…'
                                              : '正在获取歌曲…')
                                        : '暂无推荐'),
                              style: TextStyle(
                                color: ink.withValues(alpha: .73),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      RepaintBoundary(
                        child: _FeaturedRecords(
                          key: const ValueKey('featured-records'),
                          songs: widget.songs,
                          side: side,
                          spread: spread,
                          sheen: _sheen,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturedRecords extends StatelessWidget {
  const _FeaturedRecords({
    super.key,
    required this.songs,
    required this.side,
    required this.spread,
    required this.sheen,
  });
  final List<Track> songs;
  final double side, spread;
  final Animation<double> sheen;

  @override
  Widget build(BuildContext context) {
    final theme = context.colorScheme;
    final depth = songs.isEmpty ? 2 : math.min(2, songs.length - 1);
    final step = side * .70 * spread;
    return SizedBox(
      width: side + 2 * step,
      height: side,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (int i = depth; i >= 0; i--)
            if (i == 0 || spread > .001)
              Positioned(
                key: ValueKey(i),
                right: i * step,
                top: 0,
                bottom: 0,
                width: side,
                child: ExcludeSemantics(
                  child: Fade.content(
                    opacity: i == 0 ? 1 : spread,
                    child: AnimatedBuilder(
                      animation: sheen,
                      builder: (context, child) {
                        final phase = sheen.value * 2 * math.pi + i * 1.26;
                        return Transform.translate(
                          offset: Offset(0, math.sin(phase) * 1.9),
                          child: Transform.rotate(
                            angle: .078 - i * .094 + .018 * math.sin(phase),
                            child: Transform.scale(
                              scale: 1 - i * .065,
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: RepaintBoundary(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: AppShape.all(FlowRadius.row),
                            shadows: const [
                              BoxShadow(
                                color: Color(0x37000000),
                                offset: Offset(-2, 5),
                                blurRadius: 13,
                              ),
                            ],
                          ),
                          child: ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(FlowRadius.row),
                            child: MusicArtwork.network(
                              songs.isEmpty
                                  ? null
                                  : songs[i].resizedCover(i == 0 ? 512 : 256),
                              width: side,
                              height: side,
                              placeholder: ColoredBox(
                                color: Color.lerp(
                                  theme.surfaceContainer,
                                  theme.primary,
                                  .14 + i * .06,
                                )!,
                                child: Center(
                                  child: GlyphIcon(
                                    MusicGlyphs.musicNote,
                                    size: 34,
                                    color: theme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          Positioned(
            right: -4,
            bottom: -4,
            child: Plate(
              radius: null,
              padding: const EdgeInsets.all(10),
              child: GlyphIcon(
                MusicGlyphs.play,
                size: 17,
                color: theme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadioTint extends CustomPainter {
  _RadioTint(this.motion, this.base, this.primary, this.ink)
    : super(repaint: motion);
  final Animation<double> motion;
  final Color base, primary, ink;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final angle = motion.value * math.pi * 2;
    final heading = Alignment(math.cos(angle), math.sin(angle));
    final rect = Offset.zero & size;
    final shape = AppShape.all(FlowRadius.card).getOuterPath(rect);
    final gradient = LinearGradient(
      begin: heading,
      end: -heading,
      colors: [
        Color.lerp(base, primary, .08)!,
        Color.lerp(base, primary, .025)!,
        base,
      ],
    );
    canvas.drawPath(shape, Paint()..shader = gradient.createShader(rect));
    final center = Offset(
      size.width - size.height * .53 + math.cos(angle) * 9,
      size.height * (.43 + .09 * math.sin(angle)),
    );
    final shine = RadialGradient(
      colors: [
        primary.withValues(alpha: .21),
        primary.withValues(alpha: .075),
        primary.withValues(alpha: 0),
      ],
      stops: const [0, .57, 1],
    );
    canvas.drawPath(
      shape,
      Paint()
        ..shader = shine.createShader(
          Rect.fromCircle(center: center, radius: size.height * 1.6),
        ),
    );
    canvas.drawPath(
      shape,
      Paint()
        ..color = ink.withValues(alpha: .085)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );
  }

  @override
  bool shouldRepaint(_RadioTint old) =>
      old.motion != motion ||
      old.base != base ||
      old.primary != primary ||
      old.ink != ink;
}

class HorizontalSongColumnsShelf extends ConsumerWidget {
  const HorizontalSongColumnsShelf({
    super.key,
    required this.tracks,
    required this.horizontalInset,
  });

  final List<Track> tracks;
  final double horizontalInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const rowsPerColumn = 3;
    final columnCount = (tracks.length / rowsPerColumn).ceil();
    final playback = ref.watch(libraryPresentationProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return LayoutBuilder(
      builder: (context, box) => ShelfColumns(
        width: box.maxWidth - horizontalInset * 2,
        count: columnCount,
        ideal: 336,
        minimumColumns: 1,
        maximum: 504,
        builder: (context, columnWidth) => SizedBox(
          height: _songsHeight(context),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalInset),
            child: ListView.separated(
              padding: EdgeInsets.zero,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: columnCount,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: FlowGeometry.columnGap),
              itemBuilder: (context, colIdx) {
                final start = colIdx * rowsPerColumn;
                final end = math.min(start + rowsPerColumn, tracks.length);
                return SizedBox(
                  width: columnWidth,
                  child: Column(
                    children: [
                      for (int i = start; i < end; i++)
                        _CompactOpticalSongRow(
                          track: tracks[i],
                          isCurrent: playback.currentTrack == tracks[i],
                          isLiked: playback.isLiked(tracks[i]),
                          onPlay: () => controller.selectTrack(tracks, i),
                          onLike: () => controller.toggleLike(tracks[i]),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactOpticalSongRow extends StatelessWidget {
  const _CompactOpticalSongRow({
    required this.track,
    required this.isCurrent,
    required this.isLiked,
    required this.onPlay,
    required this.onLike,
  });

  final Track track;
  final bool isCurrent;
  final bool isLiked;
  final VoidCallback onPlay;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return TrackMenu(
      track: track,
      child: PressSurface(
        fill: isCurrent
            ? colorScheme.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        shape: AppShape.all(FlowRadius.row),
        onPressed: onPlay,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: FlowGeometry.rowInset,
            horizontal: FlowGeometry.rowInset,
          ),
          child: Row(
            children: [
              TrackArtwork(track: track, current: isCurrent),
              const SizedBox(width: FlowGeometry.gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(
                            color: isCurrent
                                ? Color.lerp(
                                    colorScheme.onSurface,
                                    colorScheme.primary,
                                    .50,
                                  )
                                : null,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              LiftedPress(
                child: PressSurface(
                  fill: Colors.transparent,
                  shape: AppShape.circle,
                  onPressed: onLike,
                  child: SizedBox(
                    width: FlowGeometry.thumb,
                    height: FlowGeometry.thumb,
                    child: Center(
                      child: ChangingGlyph(
                        isLiked ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
                        size: 17,
                        color: isLiked
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
