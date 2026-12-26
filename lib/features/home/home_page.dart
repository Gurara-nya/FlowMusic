import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/cover_flow_view.dart';
import '../../ui/ui.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../detail/collection_detail_page.dart';

class HomeDiscoveryBundle {
  const HomeDiscoveryBundle({
    required this.dailyOrRecSongs,
    required this.recommendedPlaylists,
    required this.toplists,
  });

  final List<Track> dailyOrRecSongs;
  final List<PlaylistSummary> recommendedPlaylists;
  final List<PlaylistSummary> toplists;
}

final homeDiscoveryProvider = FutureProvider<HomeDiscoveryBundle>((ref) async {
  ref.watch(appSettingsProvider.select((s) => s.accountProfile?.userId));
  final client = ref.watch(neteaseClientProvider);

  final results = await Future.wait([
    client.fetchDailyRecommendedSongs(),
    client.fetchRecommendedPlaylists(limit: 16),
    client.fetchToplists(),
  ]);

  return HomeDiscoveryBundle(
    dailyOrRecSongs: results[0] as List<Track>,
    recommendedPlaylists: results[1] as List<PlaylistSummary>,
    toplists: (results[2] as List<PlaylistSummary>).take(10).toList(),
  );
});

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scrollController = ScrollController();
  bool? _manualCoverFlow;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncBundle = ref.watch(homeDiscoveryProvider);
    final settings = ref.watch(appSettingsProvider);
    final size = ViewScope.sizeOf(context);
    final isMobileLandscape = size.width > size.height && size.height < 520;
    final showCoverFlow =
        _manualCoverFlow ?? (isMobileLandscape && settings.autoLandscapeCoverFlow);
    final hPad = ((size.width - 400.0) / 30.0 + 18.0).clamp(18.0, 26.0);

    return Scaffold(
      title: '推荐',
      isLoading: asyncBundle.isLoading,
      iconActions: [
        IconButtonData(
          glyph: showCoverFlow ? AppGlyphs.dashboard : MusicGlyphs.coverFlow,
          tooltip: showCoverFlow ? '切换到推荐货架' : '切换到 3D 封面流',
          onPressed: () => setState(() => _manualCoverFlow = !showCoverFlow),
        ),
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: '刷新推荐',
          onPressed: () => ref.invalidate(homeDiscoveryProvider),
        ),
      ],
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

          return asyncBundle.when(
            loading: () => const Center(child: ActivityIndicator.page()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Text(
                      '加载推荐内容失败：$err',
                      textAlign: TextAlign.center,
                      style: AppTextStyle.subheadline.of(innerContext),
                    ),
                    TonalButton(
                      label: '重试',
                      glyph: AppGlyphs.refresh,
                      onPressed: () => ref.invalidate(homeDiscoveryProvider),
                    ),
                  ],
                ),
              ),
            ),
            data: (bundle) => SpringSwap(
              resizes: false,
              duration: const Duration(milliseconds: 320),
              child: showCoverFlow
                  ? Padding(
                      key: const ValueKey('home_cover_flow'),
                      padding: EdgeInsets.only(top: topPad),
                      child: CoverFlowView(
                        items: [
                          for (final p in bundle.recommendedPlaylists)
                            CoverFlowItemData(
                              id: '${p.id}',
                              title: p.name,
                              subtitle: p.subtitle,
                              coverUrl: p.resizedCover(512),
                            ),
                        ],
                        bottomInset: bottomPad,
                        onOpen: (item) {
                          final pid = int.tryParse(item.id);
                          final matched = bundle.recommendedPlaylists
                              .where((p) => p.id == pid)
                              .firstOrNull;
                          if (matched != null) {
                            Navigator.of(innerContext).push(
                              CardPageRoute<void>(
                                builder: (_) => CollectionDetailPage(
                                  initialTitle: matched.name,
                                  initialCoverUrl: matched.coverUrl,
                                  playlistId: matched.id,
                                ),
                              ),
                            );
                          }
                        },
                        onPlay: (item) async {
                          final pid = int.tryParse(item.id);
                          if (pid == null) return;
                          final detail = await ref
                              .read(neteaseClientProvider)
                              .fetchPlaylistDetail(pid);
                          await ref
                              .read(playerControllerProvider.notifier)
                              .playQueue(detail.tracks);
                        },
                      ),
                    )
                  : RefreshScrollView(
                      key: const ValueKey('home_shelves'),
                      controller: _scrollController,
                      padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
                      semanticChildCount: 4,
                      bounces: true,
                      glyph: MusicGlyphs.musicNote,
                      onRefresh: () async {
                        ref.invalidate(homeDiscoveryProvider);
                        await ref.read(homeDiscoveryProvider.future);
                      },
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 8),
                            sliver: SliverToBoxAdapter(
                              child: _FeaturedFlowingHeroCard(
                                songs: bundle.dailyOrRecSongs,
                                isLoggedIn: settings.isLoggedIn,
                              ),
                            ),
                          ),

                        // 1. Recommended Playlists Shelf (with OpenContainer.zoom!)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 12),
                          sliver: SliverToBoxAdapter(
                            child: _ShelfHeading(
                              title: '甄选歌单',
                              subtitle: '点击封面原地弹簧展开详情',
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 228,
                            child: ListView.separated(
                              padding: EdgeInsets.symmetric(horizontal: hPad),
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              itemCount: bundle.recommendedPlaylists.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 14),
                              itemBuilder: (context, index) => PlaylistZoomCard(
                                playlist: bundle.recommendedPlaylists[index],
                                width: 164,
                              ),
                            ),
                          ),
                        ),

                        // 2. Multi-column Paged Song Recommendations
                        if (bundle.dailyOrRecSongs.isNotEmpty) ...[
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 10),
                            sliver: SliverToBoxAdapter(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _ShelfHeading(
                                      title: settings.isLoggedIn
                                          ? '每日歌曲推荐'
                                          : '热门新歌速递',
                                      subtitle: '轻点即刻播放，联动动态流光色彩',
                                    ),
                                  ),
                                  TonalButton(
                                    size: TonalButtonSize.compact,
                                    glyph: MusicGlyphs.play,
                                    label: '播放全部',
                                    onPressed: () {
                                      ref
                                          .read(
                                            playerControllerProvider.notifier,
                                          )
                                          .playQueue(bundle.dailyOrRecSongs);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: _HorizontalSongColumnsShelf(
                              tracks: bundle.dailyOrRecSongs,
                              horizontalInset: hPad,
                            ),
                          ),
                        ],

                        // 3. Official Charts Shelf
                        if (bundle.toplists.isNotEmpty) ...[
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 12),
                            sliver: SliverToBoxAdapter(
                              child: const _ShelfHeading(
                                title: '官方排行榜',
                                subtitle: '云音乐实时风向标',
                              ),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 214,
                              child: ListView.separated(
                                padding: EdgeInsets.symmetric(horizontal: hPad),
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
                                itemCount: bundle.toplists.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 14),
                                itemBuilder: (context, index) =>
                                    PlaylistZoomCard(
                                      playlist: bundle.toplists[index],
                                      width: 154,
                                    ),
                              ),
                            ),
                          ),
                        ],
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _ShelfHeading extends StatelessWidget {
  const _ShelfHeading({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTextStyle.title3.of(context, emphasized: true),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _FeaturedFlowingHeroCard extends ConsumerStatefulWidget {
  const _FeaturedFlowingHeroCard({
    required this.songs,
    required this.isLoggedIn,
  });

  final List<Track> songs;
  final bool isLoggedIn;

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
  )..repeat();

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final firstSong = widget.songs.firstOrNull;
    final cover = firstSong?.resizedCover(384);
    final primary = context.colorScheme.primary;

    return ElasticPress(
      child: AnimatedBuilder(
        animation: _sheen,
        builder: (context, child) {
          final angle = _sheen.value * 2 * math.pi;
          return DecoratedBox(
            decoration: ShapeDecoration(
              shape: AppShape.all(24),
              gradient: LinearGradient(
                begin: Alignment(math.cos(angle), math.sin(angle)),
                end: Alignment(-math.cos(angle), -math.sin(angle)),
                colors: [
                  primary,
                  Color.lerp(primary, const Color(0xFF6B2256), 0.55)!,
                  const Color(0xFF202042),
                ],
              ),
              shadows: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.24),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: child,
          );
        },
        child: PressSurface(
          fill: Colors.transparent,
          shape: AppShape.all(24),
          inkColor: const Color(0x45FFFFFF),
          onPressed: widget.songs.isEmpty
              ? null
              : () {
                  ref
                      .read(playerControllerProvider.notifier)
                      .playQueue(widget.songs);
                },
          child: SizedBox(
            height: 156,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            color: const Color(0x2EFFFFFF),
                            shape: AppShape.full,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3.5,
                            ),
                            child: Text(
                              widget.isLoggedIn ? '每日 6:00 更新' : '流光精选电台',
                              style: const TextStyle(
                                color: Color(0xFFFFFFFF),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          widget.isLoggedIn ? '每日专属推荐' : '今日流光热歌',
                          style: const TextStyle(
                            color: Color(0xFFFFFFFF),
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          firstSong != null
                              ? '${firstSong.name} · ${firstSong.artistNames} 等 ${widget.songs.length} 首'
                              : '点击开启沉浸式流光播放',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xD2FFFFFF),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(18),
                        child: (cover != null && cover.isNotEmpty)
                            ? Image.network(
                                cover,
                                width: 112,
                                height: 112,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 112,
                                height: 112,
                                color: const Color(0x26FFFFFF),
                                child: const Center(
                                  child: GlyphIcon(
                                    MusicGlyphs.musicNote,
                                    size: 36,
                                    color: Color(0xFFFFFFFF),
                                  ),
                                ),
                              ),
                      ),
                      Container(
                        margin: const EdgeInsets.all(6),
                        width: 34,
                        height: 34,
                        decoration: ShapeDecoration(
                          color: const Color(0x94000000),
                          shape: AppShape.circle,
                        ),
                        child: const Center(
                          child: GlyphIcon(
                            MusicGlyphs.play,
                            size: 17,
                            color: Color(0xFFFFFFFF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HorizontalSongColumnsShelf extends ConsumerWidget {
  const _HorizontalSongColumnsShelf({
    required this.tracks,
    required this.horizontalInset,
  });

  final List<Track> tracks;
  final double horizontalInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const rowsPerColumn = 3;
    final columnCount = (tracks.length / rowsPerColumn).ceil();
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return SizedBox(
      height: 196,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: horizontalInset),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: columnCount,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, colIdx) {
          final start = colIdx * rowsPerColumn;
          final end = math.min(start + rowsPerColumn, tracks.length);
          return SizedBox(
            width: 318,
            child: Column(
              children: [
                for (int i = start; i < end; i++)
                  _CompactOpticalSongRow(
                    track: tracks[i],
                    isCurrent: playback.currentTrack?.id == tracks[i].id,
                    isLiked: playback.isLiked(tracks[i]),
                    onPlay: () => controller.playQueue(tracks, initialIndex: i),
                    onLike: () => controller.toggleLike(tracks[i]),
                  ),
              ],
            ),
          );
        },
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
    final cover = track.resizedCover(128);

    return PressSurface(
      fill: isCurrent
          ? colorScheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      shape: AppShape.all(13),
      onPressed: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 7),
        child: Row(
          children: [
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(10),
              child: (cover != null && cover.isNotEmpty)
                  ? Image.network(
                      cover,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      width: 48,
                      height: 48,
                      color: colorScheme.primary.withValues(alpha: 0.16),
                    ),
            ),
            const SizedBox(width: 11),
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
                        .copyWith(color: isCurrent ? colorScheme.primary : null),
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
            ElasticPress(
              child: PressSurface(
                fill: Colors.transparent,
                shape: AppShape.circle,
                onPressed: onLike,
                child: SizedBox(
                  width: 34,
                  height: 34,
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
    );
  }
}
