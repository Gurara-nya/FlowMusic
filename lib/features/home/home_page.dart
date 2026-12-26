import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/flow_theme.dart';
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
  // Re-fetch when login account changes so Daily Picks reflect logged-in user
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

class HomePage extends ConsumerWidget {
  const HomePage({
    super.key,
    required this.bottomClearance,
  });

  final double bottomClearance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncBundle = ref.watch(homeDiscoveryProvider);
    final settings = ref.watch(appSettingsProvider);
    final isWide = MediaQuery.sizeOf(context).width >= FlowTheme.compactBreakpoint;
    final hPad = isWide ? FlowTheme.spacePage : FlowTheme.spacePhonePage;

    return RefreshIndicator(
      color: FlowTheme.accent,
      onRefresh: () async {
        ref.invalidate(homeDiscoveryProvider);
        await ref.read(homeDiscoveryProvider.future);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, isWide ? 22 : 16, hPad, 12),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '推荐',
                          style: Theme.of(context).textTheme.headlineLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          settings.isLoggedIn
                              ? '你好，${settings.accountProfile!.nickname} · 好的音乐，没有围墙'
                              : '网易云音乐直连 · 好的音乐，没有围墙',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新推荐',
                    onPressed: () => ref.invalidate(homeDiscoveryProvider),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
          ),
          ...asyncBundle.when(
            loading: () => [
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CircularProgressIndicator(color: FlowTheme.accent),
                ),
              ),
            ],
            error: (err, _) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.cloud_off_rounded,
                          size: 42,
                          color: FlowTheme.accent,
                        ),
                        const SizedBox(height: 12),
                        Text('加载推荐内容失败：$err', textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => ref.invalidate(homeDiscoveryProvider),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            data: (bundle) => [
              // 1. Dynamic Flowing Hero Cards
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                sliver: SliverToBoxAdapter(
                  child: _FeaturedHeroRow(
                    songs: bundle.dailyOrRecSongs,
                    topChart: bundle.toplists.firstOrNull,
                    isLoggedIn: settings.isLoggedIn,
                  ),
                ),
              ),

              // 2. Recommended Playlists Horizontal Cover Shelf
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 28, hPad, 12),
                sliver: SliverToBoxAdapter(
                  child: _SectionHeader(
                    title: '甄选歌单',
                    subtitle: '随封面色彩而动的精选歌单',
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 232,
                  child: ListView.separated(
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: bundle.recommendedPlaylists.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final playlist = bundle.recommendedPlaylists[index];
                      return _PlaylistCoverCard(playlist: playlist);
                    },
                  ),
                ),
              ),

              // 3. Horizontal Multi-Column Song Shelf (Coda style)
              if (bundle.dailyOrRecSongs.isNotEmpty) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 12),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: _SectionHeader(
                            title: settings.isLoggedIn ? '每日歌曲推荐' : '热门新歌速递',
                            subtitle: '轻点即刻播放，体验流光逐字歌词',
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            ref
                                .read(playerControllerProvider.notifier)
                                .playQueue(bundle.dailyOrRecSongs);
                          },
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('播放全部'),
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

              // 4. Official Charts Shelf
              if (bundle.toplists.isNotEmpty) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 28, hPad, 12),
                  sliver: SliverToBoxAdapter(
                    child: const _SectionHeader(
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
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        return _PlaylistCoverCard(
                          playlist: bundle.toplists[index],
                          width: 156,
                        );
                      },
                    ),
                  ),
                ),
              ],

              SliverToBoxAdapter(child: SizedBox(height: bottomClearance)),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineMedium),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}

class _FeaturedHeroRow extends ConsumerStatefulWidget {
  const _FeaturedHeroRow({
    required this.songs,
    required this.topChart,
    required this.isLoggedIn,
  });

  final List<Track> songs;
  final PlaylistSummary? topChart;
  final bool isLoggedIn;

  @override
  ConsumerState<_FeaturedHeroRow> createState() => _FeaturedHeroRowState();
}

class _FeaturedHeroRowState extends ConsumerState<_FeaturedHeroRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheenController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  )..repeat();

  @override
  void dispose() {
    _sheenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final firstSong = widget.songs.firstOrNull;
    final cover = firstSong?.resizedCover(384);

    return AnimatedBuilder(
      animation: _sheenController,
      builder: (context, _) {
        final angle = _sheenController.value * 2 * math.pi;
        return GestureDetector(
          onTap: widget.songs.isEmpty
              ? null
              : () {
                  ref
                      .read(playerControllerProvider.notifier)
                      .playQueue(widget.songs);
                },
          child: Container(
            height: 158,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
              gradient: LinearGradient(
                begin: Alignment(math.cos(angle), math.sin(angle)),
                end: Alignment(-math.cos(angle), -math.sin(angle)),
                colors: const [
                  Color(0xFFEC4949),
                  Color(0xFF8B2657),
                  Color(0xFF28244E),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: FlowTheme.accent.withValues(alpha: 0.25),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            widget.isLoggedIn ? '每日 6:00 更新' : '流光精选电台',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          widget.isLoggedIn ? '每日专属推荐' : '今日流光热歌',
                          style: const TextStyle(
                            color: Colors.white,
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
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.82),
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
                      ClipRRect(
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
                                color: Colors.white12,
                                child: const Icon(
                                  Icons.music_note_rounded,
                                  color: Colors.white,
                                  size: 36,
                                ),
                              ),
                      ),
                      Container(
                        margin: const EdgeInsets.all(6),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.55),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlaylistCoverCard extends StatelessWidget {
  const _PlaylistCoverCard({
    required this.playlist,
    this.width = 168,
  });

  final PlaylistSummary playlist;
  final double width;

  @override
  Widget build(BuildContext context) {
    final cover = playlist.resizedCover(384);
    return GestureDetector(
      onTap: () => CollectionDetailPage.openPlaylist(context, playlist),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.16),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (cover != null && cover.isNotEmpty)
                        Image.network(
                          cover,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _fallback(),
                        )
                      else
                        _fallback(),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black.withValues(alpha: 0.52),
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 19,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              playlist.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.25,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              playlist.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback() {
    return Container(
      color: const Color(0xFF282338),
      child: const Icon(Icons.queue_music_rounded, color: Colors.white38),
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
      height: 198,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: horizontalInset),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: columnCount,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, colIdx) {
          final start = colIdx * rowsPerColumn;
          final end = math.min(start + rowsPerColumn, tracks.length);
          return SizedBox(
            width: 316,
            child: Column(
              children: [
                for (int i = start; i < end; i++)
                  _CompactSongRow(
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

class _CompactSongRow extends StatelessWidget {
  const _CompactSongRow({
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
    final cover = track.resizedCover(128);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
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
                      color: Colors.white12,
                      child: const Icon(Icons.music_note_rounded, size: 20),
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
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? FlowTheme.accent : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artistNames,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onLike,
              icon: Icon(
                isLiked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color: isLiked ? FlowTheme.accent : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
