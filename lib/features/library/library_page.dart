import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/cover_flow_view.dart';
import '../../design_system/flow_theme.dart';
import '../../design_system/glass_surface.dart';
import '../detail/collection_detail_page.dart';
import '../home/home_page.dart';
import 'login_sheet.dart';

final userPlaylistsProvider = FutureProvider<List<PlaylistSummary>>((
  ref,
) async {
  final profile = ref.watch(
    appSettingsProvider.select((s) => s.accountProfile),
  );
  if (profile == null) return const [];
  return ref.watch(neteaseClientProvider).fetchUserPlaylists(profile.userId);
});

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({
    super.key,
    required this.bottomClearance,
    required this.forceCoverFlow,
    required this.onToggleCoverFlow,
  });

  final double bottomClearance;
  final bool forceCoverFlow;
  final VoidCallback onToggleCoverFlow;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final userPlaylistsAsync = ref.watch(userPlaylistsProvider);
    final discoveryAsync = ref.watch(homeDiscoveryProvider);

    final isWide = MediaQuery.sizeOf(context).width >= FlowTheme.compactBreakpoint;
    final hPad = isWide ? FlowTheme.spacePage : FlowTheme.spacePhonePage;

    final userPlaylists = userPlaylistsAsync.value ?? const <PlaylistSummary>[];
    final fallbackPlaylists =
        discoveryAsync.value?.recommendedPlaylists ?? const <PlaylistSummary>[];

    // Assemble items for 3D Cover Flow (User playlists -> Liked/Recent -> Recommended)
    if (widget.forceCoverFlow) {
      final cfPlaylists = userPlaylists.isNotEmpty
          ? userPlaylists
          : fallbackPlaylists;
      final cfItems = <CoverFlowItemData>[
        if (playback.likedTracks.isNotEmpty)
          CoverFlowItemData(
            id: 'local_liked',
            title: '我喜欢的音乐',
            subtitle: '${playback.likedTracks.length} 首红心收藏',
            coverUrl: playback.likedTracks.first.resizedCover(512),
          ),
        if (playback.recentTracks.isNotEmpty)
          CoverFlowItemData(
            id: 'local_recent',
            title: '最近播放',
            subtitle: '本机记录 ${playback.recentTracks.length} 首',
            coverUrl: playback.recentTracks.first.resizedCover(512),
          ),
        for (final p in cfPlaylists)
          CoverFlowItemData(
            id: 'pl_${p.id}',
            title: p.name,
            subtitle: p.subtitle,
            coverUrl: p.resizedCover(512),
          ),
      ];

      return CoverFlowView(
        items: cfItems,
        bottomInset: widget.bottomClearance,
        onOpen: (item) => _handleCoverFlowAction(
          context,
          item,
          playback,
          cfPlaylists,
          playImmediately: false,
        ),
        onPlay: (item) => _handleCoverFlowAction(
          context,
          item,
          playback,
          cfPlaylists,
          playImmediately: true,
        ),
      );
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, isWide ? 22 : 16, hPad, 14),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '音乐库',
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
                FloatingGlassCircleButton(
                  icon: Icons.view_carousel_rounded,
                  diameter: 40,
                  iconSize: 20,
                  tooltip: '3D 封面流浏览',
                  onTap: widget.onToggleCoverFlow,
                ),
              ],
            ),
          ),
        ),

        // NetEase Account Card
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 18),
          sliver: SliverToBoxAdapter(
            child: _AccountBannerCard(settings: settings),
          ),
        ),

        // Quick Dual Hero Cards: Liked Songs (Coda style: first song cover + white heart) & Recent Plays
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 22),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: _QuickCollectionHeroCard(
                    title: '我喜欢的音乐',
                    subtitle: '${playback.likedTracks.length} 首歌曲',
                    coverUrl: playback.likedTracks.firstOrNull?.resizedCover(
                      320,
                    ),
                    accentColor: FlowTheme.accent,
                    centerIcon: Icons.favorite_rounded,
                    onTap: () {
                      CollectionDetailPage.openPreloaded(
                        context,
                        CollectionDetailData(
                          id: -1,
                          title: '我喜欢的音乐',
                          subtitle: '本机收藏 · ${playback.likedTracks.length} 首',
                          coverUrl: playback.likedTracks.firstOrNull?.coverUrl,
                          tracks: playback.likedTracks,
                        ),
                      );
                    },
                    onPlay: playback.likedTracks.isEmpty
                        ? null
                        : () => controller.playQueue(playback.likedTracks),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _QuickCollectionHeroCard(
                    title: '最近播放',
                    subtitle: '${playback.recentTracks.length} 首记录',
                    coverUrl: playback.recentTracks.firstOrNull?.resizedCover(
                      320,
                    ),
                    accentColor: const Color(0xFF4355B9),
                    centerIcon: Icons.history_rounded,
                    onTap: () {
                      CollectionDetailPage.openPreloaded(
                        context,
                        CollectionDetailData(
                          id: -2,
                          title: '最近播放',
                          subtitle: '本机记录 · ${playback.recentTracks.length} 首',
                          coverUrl: playback.recentTracks.firstOrNull?.coverUrl,
                          tracks: playback.recentTracks,
                        ),
                      );
                    },
                    onPlay: playback.recentTracks.isEmpty
                        ? null
                        : () => controller.playQueue(playback.recentTracks),
                  ),
                ),
              ],
            ),
          ),
        ),

        // User's NetEase Playlists (when logged in)
        if (settings.isLoggedIn) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 12),
            sliver: SliverToBoxAdapter(
              child: Text(
                '网易云歌单 (${userPlaylists.length})',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
          ),
          userPlaylistsAsync.when(
            loading: () => const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(color: FlowTheme.accent),
                ),
              ),
            ),
            error: (e, _) => SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: Text('加载用户歌单失败：$e'),
              ),
            ),
            data: (playlists) => SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.75,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final p = playlists[index];
                    final cover = p.resizedCover(384);
                    return GestureDetector(
                      onTap: () =>
                          CollectionDetailPage.openPlaylist(context, p),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 1,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                FlowTheme.radiusCover,
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (cover != null && cover.isNotEmpty)
                                    Image.network(cover, fit: BoxFit.cover)
                                  else
                                    Container(color: Colors.white12),
                                  if (p.isLikedList)
                                    Container(
                                      color: Colors.black.withValues(
                                        alpha: 0.25,
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.favorite_rounded,
                                          color: Colors.white,
                                          size: 42,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            '${p.trackCount} 首',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  },
                  childCount: playlists.length,
                ),
              ),
            ),
          ),
        ],

        // Recent Tracks inline preview
        if (playback.recentTracks.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '最近听过',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: controller.clearRecentPlays,
                    child: const Text('清空'),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad - 6),
            sliver: SliverList.builder(
              itemCount: playback.recentTracks.take(15).length,
              itemBuilder: (context, index) {
                final t = playback.recentTracks[index];
                final cover = t.resizedCover(128);
                return ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: (cover != null && cover.isNotEmpty)
                        ? Image.network(
                            cover,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                          )
                        : Container(width: 44, height: 44, color: Colors.white12),
                  ),
                  title: Text(
                    t.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    t.artistNames,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    t.formattedDuration,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  onTap: () => controller.playQueue(
                    playback.recentTracks,
                    initialIndex: index,
                  ),
                );
              },
            ),
          ),
        ],

        SliverToBoxAdapter(child: SizedBox(height: widget.bottomClearance)),
      ],
    );
  }

  Future<void> _handleCoverFlowAction(
    BuildContext context,
    CoverFlowItemData item,
    PlaybackState playback,
    List<PlaylistSummary> playlists, {
    required bool playImmediately,
  }) async {
    final controller = ref.read(playerControllerProvider.notifier);
    if (item.id == 'local_liked') {
      if (playImmediately) {
        await controller.playQueue(playback.likedTracks);
      } else {
        await CollectionDetailPage.openPreloaded(
          context,
          CollectionDetailData(
            id: -1,
            title: '我喜欢的音乐',
            subtitle: '${playback.likedTracks.length} 首',
            coverUrl: playback.likedTracks.firstOrNull?.coverUrl,
            tracks: playback.likedTracks,
          ),
        );
      }
      return;
    }

    if (item.id == 'local_recent') {
      if (playImmediately) {
        await controller.playQueue(playback.recentTracks);
      } else {
        await CollectionDetailPage.openPreloaded(
          context,
          CollectionDetailData(
            id: -2,
            title: '最近播放',
            subtitle: '${playback.recentTracks.length} 首',
            coverUrl: playback.recentTracks.firstOrNull?.coverUrl,
            tracks: playback.recentTracks,
          ),
        );
      }
      return;
    }

    if (item.id.startsWith('pl_')) {
      final plId = int.tryParse(item.id.substring(3));
      if (plId == null) return;
      final matched = playlists.where((p) => p.id == plId).firstOrNull;
      if (playImmediately) {
        final detail = await ref
            .read(neteaseClientProvider)
            .fetchPlaylistDetail(plId);
        await controller.playQueue(detail.tracks);
      } else if (matched != null && context.mounted) {
        await CollectionDetailPage.openPlaylist(context, matched);
      }
    }
  }
}

class _AccountBannerCard extends ConsumerWidget {
  const _AccountBannerCard({required this.settings});

  final AppSettingsState settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = settings.accountProfile;

    return GlassSurface(
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: FlowTheme.accent.withValues(alpha: 0.18),
            backgroundImage: profile?.avatarUrl != null
                ? NetworkImage(profile!.avatarUrl!)
                : null,
            child: profile?.avatarUrl == null
                ? const Icon(
                    Icons.music_note_rounded,
                    color: FlowTheme.accent,
                    size: 26,
                  )
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile?.nickname ?? '登录网易云音乐',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (profile?.isVip == true)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          gradient: FlowTheme.accentGradient,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '黑胶 VIP',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  profile != null
                      ? (profile.signature?.isNotEmpty == true
                            ? profile.signature!
                            : '已同步云端歌单与高品质音质权限')
                      : '同步你的红心歌单、每日推荐与无损音源权限',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (profile == null)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: FlowTheme.accent,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              onPressed: () => NeteaseLoginSheet.show(context),
              child: const Text('登录'),
            )
          else
            TextButton(
              onPressed: () => ref.read(appSettingsProvider.notifier).logout(),
              child: const Text('退出'),
            ),
        ],
      ),
    );
  }
}

class _QuickCollectionHeroCard extends StatelessWidget {
  const _QuickCollectionHeroCard({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.centerIcon,
    required this.onTap,
    this.coverUrl,
    this.onPlay,
  });

  final String title;
  final String subtitle;
  final String? coverUrl;
  final Color accentColor;
  final IconData centerIcon;
  final VoidCallback onTap;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 132,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
          color: accentColor,
          boxShadow: [
            BoxShadow(
              color: accentColor.withValues(alpha: 0.25),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (coverUrl != null && coverUrl!.isNotEmpty)
                Image.network(coverUrl!, fit: BoxFit.cover),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accentColor.withValues(alpha: 0.68),
                      Colors.black.withValues(alpha: 0.62),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(centerIcon, color: Colors.white, size: 24),
                        const Spacer(),
                        if (onPlay != null)
                          GestureDetector(
                            onTap: onPlay,
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.24),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
