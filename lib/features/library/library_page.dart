import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/cover_flow_view.dart';
import '../../ui/ui.dart';
import '../../widgets/playlist_zoom_card.dart';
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
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  bool? _manualCoverFlow;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final userPlaylistsAsync = ref.watch(userPlaylistsProvider);
    final discoveryAsync = ref.watch(homeDiscoveryProvider);

    final size = ViewScope.sizeOf(context);
    final isMobileLandscape = size.width > size.height && size.height < 520;
    final showCoverFlow =
        _manualCoverFlow ?? (isMobileLandscape && settings.autoLandscapeCoverFlow);
    final hPad = ((size.width - 400.0) / 30.0 + 18.0).clamp(18.0, 26.0);

    final userPlaylists = userPlaylistsAsync.value ?? const <PlaylistSummary>[];
    final fallbackPlaylists =
        discoveryAsync.value?.recommendedPlaylists ?? const <PlaylistSummary>[];

    return Scaffold(
      title: '音乐库',
      isLoading: settings.isLoggedIn && userPlaylistsAsync.isLoading,
      iconActions: [
        IconButtonData(
          glyph: showCoverFlow ? AppGlyphs.dashboard : MusicGlyphs.coverFlow,
          tooltip: showCoverFlow ? '切换到资料网格' : '切换到 3D 封面流',
          onPressed: () => setState(() => _manualCoverFlow = !showCoverFlow),
        ),
        if (!settings.isLoggedIn)
          IconButtonData(
            glyph: MusicGlyphs.qrCode,
            tooltip: '登录网易云音乐',
            onPressed: () => NeteaseLoginSheet.show(context),
          )
        else
          IconButtonData(
            glyph: AppGlyphs.refresh,
            tooltip: '刷新云端歌单',
            onPressed: () => ref.invalidate(userPlaylistsProvider),
          ),
      ],
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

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

          return SpringSwap(
            resizes: false,
            duration: const Duration(milliseconds: 320),
            child: showCoverFlow
                ? Padding(
                    key: const ValueKey('library_cover_flow'),
                    padding: EdgeInsets.only(top: topPad),
                    child: CoverFlowView(
                      items: cfItems,
                      bottomInset: bottomPad,
                      onOpen: (item) => _handleCoverFlowAction(
                        innerContext,
                        item,
                        playback,
                        cfPlaylists,
                        playImmediately: false,
                      ),
                      onPlay: (item) => _handleCoverFlowAction(
                        innerContext,
                        item,
                        playback,
                        cfPlaylists,
                        playImmediately: true,
                      ),
                    ),
                  )
                : CustomScrollView(
                    key: const ValueKey('library_standard'),
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      // 1. Account Card
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          hPad,
                          topPad + 10,
                          hPad,
                          16,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _AccountOpticalCard(settings: settings),
                        ),
                      ),

                      // 2. Dual Hero Zoom Cards (Liked Songs & Recent Plays)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 22),
                        sliver: SliverToBoxAdapter(
                          child: Row(
                            spacing: 14,
                            children: [
                              Expanded(
                                child: _ZoomHeroCollectionCard(
                                  title: '我喜欢的音乐',
                                  subtitle: '${playback.likedTracks.length} 首歌曲',
                                  coverUrl: playback.likedTracks.firstOrNull
                                      ?.resizedCover(320),
                                  accentColor: innerContext.colorScheme.primary,
                                  glyph: MusicGlyphs.heartSolid,
                                  detail: CollectionDetailData(
                                    id: -1,
                                    title: '我喜欢的音乐',
                                    subtitle:
                                        '本机红心收藏 · ${playback.likedTracks.length} 首',
                                    coverUrl: playback
                                        .likedTracks
                                        .firstOrNull
                                        ?.coverUrl,
                                    tracks: playback.likedTracks,
                                  ),
                                  onPlayAll: playback.likedTracks.isEmpty
                                      ? null
                                      : () => controller.playQueue(
                                          playback.likedTracks,
                                        ),
                                ),
                              ),
                              Expanded(
                                child: _ZoomHeroCollectionCard(
                                  title: '最近播放',
                                  subtitle:
                                      '${playback.recentTracks.length} 首记录',
                                  coverUrl: playback.recentTracks.firstOrNull
                                      ?.resizedCover(320),
                                  accentColor: const Color(0xFF4254B8),
                                  glyph: AppGlyphs.clock,
                                  detail: CollectionDetailData(
                                    id: -2,
                                    title: '最近播放',
                                    subtitle:
                                        '本机记录 · ${playback.recentTracks.length} 首',
                                    coverUrl: playback
                                        .recentTracks
                                        .firstOrNull
                                        ?.coverUrl,
                                    tracks: playback.recentTracks,
                                  ),
                                  onPlayAll: playback.recentTracks.isEmpty
                                      ? null
                                      : () => controller.playQueue(
                                          playback.recentTracks,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // 3. Logged-in NetEase User Playlists
                      if (settings.isLoggedIn) ...[
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 12),
                          sliver: SliverToBoxAdapter(
                            child: Text(
                              '网易云歌单 (${userPlaylists.length})',
                              style: AppTextStyle.title3.of(
                                innerContext,
                                emphasized: true,
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.symmetric(horizontal: hPad),
                          sliver: SliverToBoxAdapter(
                            child: MotionWrap(
                              spacing: 14,
                              runSpacing: 18,
                              children: [
                                for (final p in userPlaylists)
                                  SizedBox(
                                    key: ValueKey(p.id),
                                    width: 164,
                                    height: 224,
                                    child: PlaylistZoomCard(
                                      playlist: p,
                                      width: 164,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // 4. Recent tracks virtualized list
                      if (playback.recentTracks.isNotEmpty) ...[
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
                          sliver: SliverToBoxAdapter(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '最近听过',
                                    style: AppTextStyle.title3.of(
                                      innerContext,
                                      emphasized: true,
                                    ),
                                  ),
                                ),
                                TonalButton(
                                  size: TonalButtonSize.compact,
                                  label: '清空',
                                  onPressed: controller.clearRecentPlays,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            hPad - 6,
                            0,
                            hPad - 6,
                            bottomPad,
                          ),
                          sliver: SuperSliverList(
                            extentEstimation: (index, _) => 58.0,
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final t = playback.recentTracks[index];
                                final cover = t.resizedCover(128);
                                final isCurrent =
                                    playback.currentTrack?.id == t.id;
                                final cs = context.colorScheme;
                                return PressSurface(
                                  fill: isCurrent
                                      ? cs.primary.withValues(alpha: 0.10)
                                      : Colors.transparent,
                                  shape: AppShape.all(14),
                                  onPressed: () => controller.playQueue(
                                    playback.recentTracks,
                                    initialIndex: index,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    child: Row(
                                      children: [
                                        ClipRSuperellipse(
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                          child:
                                              (cover != null &&
                                                  cover.isNotEmpty)
                                              ? Image.network(
                                                  cover,
                                                  width: 42,
                                                  height: 42,
                                                  fit: BoxFit.cover,
                                                )
                                              : Container(
                                                  width: 42,
                                                  height: 42,
                                                  color: cs.primary.withValues(
                                                    alpha: 0.15,
                                                  ),
                                                ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                t.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTextStyle.subheadline
                                                    .of(
                                                      context,
                                                      emphasized: true,
                                                    )
                                                    .copyWith(
                                                      color: isCurrent
                                                          ? cs.primary
                                                          : null,
                                                    ),
                                              ),
                                              Text(
                                                t.artistNames,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTextStyle.caption1
                                                    .of(context)
                                                    .copyWith(
                                                      color: cs
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          t.formattedDuration,
                                          style: AppTextStyle.caption1
                                              .of(context)
                                              .copyWith(
                                                color: cs.onSurfaceVariant,
                                                fontFeatures: const [
                                                  ui.FontFeature
                                                      .tabularFigures(),
                                                ],
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                              childCount:
                                  playback.recentTracks.take(20).length,
                            ),
                          ),
                        ),
                      ] else
                        SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                    ],
                  ),
          );
        },
      ),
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
        await Navigator.of(context).push(
          CardPageRoute<void>(
            builder: (_) => CollectionDetailPage(
              initialTitle: matched.name,
              initialCoverUrl: matched.coverUrl,
              playlistId: matched.id,
            ),
          ),
        );
      }
    }
  }
}

class _AccountOpticalCard extends ConsumerWidget {
  const _AccountOpticalCard({required this.settings});

  final AppSettingsState settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final profile = settings.accountProfile;

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.card.colorOf(colorScheme),
        shape: AppShape.all(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipOval(
              child: profile?.avatarUrl != null
                  ? Image.network(
                      profile!.avatarUrl!,
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      width: 50,
                      height: 50,
                      color: colorScheme.primary.withValues(alpha: 0.16),
                      child: Center(
                        child: GlyphIcon(
                          MusicGlyphs.user,
                          size: 24,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: ChangingText(
                          profile?.nickname ?? '登录网易云音乐',
                          style: AppTextStyle.headline.of(context),
                        ),
                      ),
                      if (profile?.isVip == true)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: ShapeDecoration(
                            color: colorScheme.primary,
                            shape: AppShape.full,
                          ),
                          child: Text(
                            '黑胶 VIP',
                            style: TextStyle(
                              color: colorScheme.onPrimary,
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
                              : '已同步云端歌单与高品质无损音源权限')
                        : '同步你的红心歌单、每日推荐与无损音源权限',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (profile == null)
              TonalButton(
                label: '登录',
                glyph: MusicGlyphs.qrCode,
                onPressed: () => NeteaseLoginSheet.show(context),
              )
            else
              TonalButton(
                size: TonalButtonSize.compact,
                label: '退出',
                onPressed: () => ref.read(appSettingsProvider.notifier).logout(),
              ),
          ],
        ),
      ),
    );
  }
}

class _ZoomHeroCollectionCard extends StatelessWidget {
  const _ZoomHeroCollectionCard({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.glyph,
    required this.detail,
    this.coverUrl,
    this.onPlayAll,
  });

  final String title;
  final String subtitle;
  final String? coverUrl;
  final Color accentColor;
  final Glyph glyph;
  final CollectionDetailData detail;
  final VoidCallback? onPlayAll;

  @override
  Widget build(BuildContext context) {
    return ZoomCollectionTrigger(
      radius: 22,
      detailBuilder: (_) => CollectionDetailPage(
        initialTitle: detail.title,
        initialCoverUrl: detail.coverUrl,
        preloadedDetail: detail,
      ),
      cardBuilder: (context, open) => ElasticPress(
        child: PressSurface(
          fill: accentColor,
          shape: AppShape.all(22),
          inkColor: const Color(0x45FFFFFF),
          onPressed: open,
          child: SizedBox(
            height: 132,
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(22),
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
                          accentColor.withValues(alpha: 0.72),
                          const Color(0xA6000000),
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
                            GlyphIcon(
                              glyph,
                              size: 23,
                              color: const Color(0xFFFFFFFF),
                            ),
                            const Spacer(),
                            if (onPlayAll != null)
                              GestureDetector(
                                onTap: onPlayAll,
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: const Color(0x42FFFFFF),
                                    shape: AppShape.circle,
                                  ),
                                  child: const SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: Center(
                                      child: GlyphIcon(
                                        MusicGlyphs.play,
                                        size: 16,
                                        color: Color(0xFFFFFFFF),
                                      ),
                                    ),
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
                            color: Color(0xFFFFFFFF),
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        RollingText(
                          subtitle,
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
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
        ),
      ),
    );
  }
}
