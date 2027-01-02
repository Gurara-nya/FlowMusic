import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/library/saved_collections.dart';
import '../../core/models/music_models.dart';
import '../../core/player/listening_progress.dart';
import '../../core/player/player_controller.dart';
import '../../core/player/recent_history_sync.dart';
import '../../core/providers/ximalaya_client.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/track_menu.dart';
import '../detail/collection_detail_page.dart';
import '../explore/explore_page.dart';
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

final ximalayaSubscribedAlbumsProvider = FutureProvider<List<PlaylistSummary>>((
  ref,
) async {
  final profile = ref.watch(
    appSettingsProvider.select((s) => s.ximalayaAccountProfile),
  );
  if (profile == null) return const [];
  return ref.watch(ximalayaClientProvider).fetchSubscribedAlbums();
});

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  @override
  Widget build(BuildContext context) {
    final platform = ref.watch(browsePlatformProvider);
    final isSpoken = platform == MusicPlatformId.ximalaya;
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final sync = ref.watch(recentHistorySyncProvider);
    final userPlaylistsAsync = isSpoken
        ? ref.watch(ximalayaSubscribedAlbumsProvider)
        : ref.watch(userPlaylistsProvider);
    final cloudHistoryAsync = isSpoken
        ? ref.watch(ximalayaCloudHistoryProvider)
        : null;
    final isPlatformLoggedIn = settings.isLoggedInFor(platform);

    return MusicPage(
      title: '音乐库',
      hasSources: false,
      isLoading:
          isPlatformLoggedIn &&
          (sync.isSyncing ||
              userPlaylistsAsync.isRefreshing ||
              (cloudHistoryAsync?.isRefreshing ?? false)),
      onRefresh: () => refreshPlatformLibrary(
        ref,
        context,
        platform: platform,
        controller: controller,
      ),
      body: Builder(
        builder: (innerContext) => LibraryBody(
          topPad: innerContext.contentTopPadding,
          bottomPad: BottomInsetScope.of(innerContext) + 28.0,
        ),
      ),
    );
  }
}

Future<void> refreshPlatformLibrary(
  WidgetRef ref,
  BuildContext context, {
  required MusicPlatformId platform,
  required PlayerController controller,
}) async {
  final isSpoken = platform == MusicPlatformId.ximalaya;
  final settings = ref.read(appSettingsProvider);
  await Future.wait<void>([
    controller.reloadLocalLibrary(),
    if (!isSpoken && settings.isLoggedIn) ...[
      ref.read(recentHistorySyncProvider.notifier).syncNetease(),
      ref.refresh(userPlaylistsProvider.future).then((_) {}),
    ],
    if (isSpoken && settings.isXimalayaLoggedIn) ...[
      ref.read(recentHistorySyncProvider.notifier).syncXimalaya(),
      ref.refresh(ximalayaSubscribedAlbumsProvider.future).then((_) {}),
      ref.refresh(ximalayaCloudHistoryProvider.future).then((_) {}),
    ],
  ]);
  if (context.mounted) {
    BannerHost.maybeOf(
      context,
    )?.show(isSpoken ? '已刷新喜马拉雅订阅与云端收听历史' : '已刷新网易云音乐库与最近播放');
  }
}

class LibraryBody extends ConsumerWidget {
  const LibraryBody({
    super.key,
    required this.topPad,
    required this.bottomPad,
  });

  final double topPad;
  final double bottomPad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = ref.watch(browsePlatformProvider);
    final isSpoken = platform == MusicPlatformId.ximalaya;
    final settings = ref.watch(appSettingsProvider);
    final allSaved = ref.watch(savedCollectionsProvider);
    final saved = allSaved.where((e) => e.platform == platform).toList();
    final playback = ref.watch(libraryPresentationProvider);
    final likedTracks = playback.likedFor(platform);
    final localRecentTracks = playback.recentFor(platform);
    final progress = isSpoken ? ref.watch(listeningProgressProvider) : null;
    final controller = ref.read(playerControllerProvider.notifier);
    final sync = ref.watch(recentHistorySyncProvider);

    final userPlaylistsAsync = isSpoken
        ? ref.watch(ximalayaSubscribedAlbumsProvider)
        : ref.watch(userPlaylistsProvider);
    final cloudHistoryAsync = isSpoken
        ? ref.watch(ximalayaCloudHistoryProvider)
        : null;
    final isPlatformLoggedIn = settings.isLoggedInFor(platform);

    final cloudHistory = isSpoken
        ? ((cloudHistoryAsync?.value?.isNotEmpty == true)
              ? cloudHistoryAsync!.value!
              : sync.ximalayaCloudHistory)
        : const <XimalayaCloudHistoryEntry>[];
    final spokenHistory = isSpoken
        ? mergeSpokenHistory(
            cloud: cloudHistory,
            localRecent: localRecentTracks,
            progress: progress ?? const ListeningProgressState(),
          )
        : const <SpokenHistoryItem>[];
    final neteaseMergedRecent = isSpoken
        ? const <Track>[]
        : mergeNeteaseRecentTracks(
            cloud: sync.neteaseCloudSongs,
            localRecent: localRecentTracks,
            localTimestamps: playback.localPlayTimestamps,
          );
    final recentTracks = isSpoken ? localRecentTracks : neteaseMergedRecent;
    final recentHeroTracks = isSpoken
        ? [for (final h in spokenHistory) h.track]
        : neteaseMergedRecent;

    final hPad = context.listInsets.margin;
    final liveCollections = userPlaylistsAsync.value;
    final cloudCollections = (liveCollections != null && liveCollections.isNotEmpty)
        ? liveCollections
        : (isSpoken
              ? sync.ximalayaSubscribedAlbums
              : sync.neteaseUserPlaylists);
    final innerContext = context;
    {

          return CustomScrollView(
            key: const ValueKey('library_standard'),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              // 1. Account Card (per active source)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 16),
                sliver: SliverToBoxAdapter(
                  child: isSpoken
                      ? _XimalayaAccountOpticalCard(settings: settings)
                      : _AccountOpticalCard(settings: settings),
                ),
              ),

              // 2. Dual Hero Zoom Cards (Liked & Recent Plays for this source)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 22),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    spacing: FlowGeometry.columnGap,
                    children: [
                      Expanded(
                        child: _ZoomHeroCollectionCard(
                          title: isSpoken ? '我喜欢的声音' : '我喜欢的音乐',
                          subtitle: isSpoken
                              ? '${likedTracks.length} 集节目'
                              : '${likedTracks.length} 首歌曲',
                          coverUrl: likedTracks.firstOrNull?.resizedCover(512),
                          accentColor: innerContext.colorScheme.primary,
                          glyph: MusicGlyphs.heartSolid,
                          detail: CollectionDetailData(
                            id: isSpoken ? -11 : -1,
                            title: isSpoken ? '我喜欢的声音' : '我喜欢的音乐',
                            subtitle:
                                '本机红心收藏 · ${likedTracks.length} ${isSpoken ? "集" : "首"}',
                            coverUrl: likedTracks.firstOrNull?.coverUrl,
                            tracks: likedTracks,
                            platform: platform,
                          ),
                          onPlayAll: likedTracks.isEmpty
                              ? null
                              : () => controller.playQueue(likedTracks),
                        ),
                      ),
                      Expanded(
                        child: _ZoomHeroCollectionCard(
                          title: isSpoken ? '最近收听' : '最近播放',
                          subtitle: isSpoken && cloudHistory.isNotEmpty
                              ? '${recentHeroTracks.length} 条记录 · 含云端'
                              : (!isSpoken && sync.neteaseCloudSongs.isNotEmpty
                                    ? '${recentHeroTracks.length} 首歌曲 · 含云端'
                                    : '${recentHeroTracks.length} 条记录'),
                          coverUrl:
                              recentHeroTracks.firstOrNull?.resizedCover(512),
                          accentColor: const Color(0xFF4254B8),
                          glyph: AppGlyphs.clock,
                          detail: CollectionDetailData(
                            id: isSpoken ? -12 : -2,
                            title: isSpoken ? '最近收听' : '最近播放',
                            subtitle: isSpoken && cloudHistory.isNotEmpty
                                ? '云端与本机记录 · ${recentHeroTracks.length} 集'
                                : (!isSpoken && sync.neteaseCloudSongs.isNotEmpty
                                      ? '云端与本机记录 · ${recentHeroTracks.length} 首'
                                      : '本机记录 · ${recentHeroTracks.length} ${isSpoken ? "集" : "首"}'),
                            coverUrl: recentHeroTracks.firstOrNull?.coverUrl,
                            tracks: recentHeroTracks,
                            platform: platform,
                          ),
                          onPlayAll: recentHeroTracks.isEmpty
                              ? null
                              : () {
                                  if (isSpoken && spokenHistory.isNotEmpty) {
                                    controller.resumeSpokenEpisode(
                                      spokenHistory.first.track,
                                      initialPosition:
                                          spokenHistory.first.resumePosition,
                                    );
                                  } else {
                                    controller.playQueue(recentHeroTracks);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        saved.isEmpty ? '我的收藏' : '我的收藏 (${saved.length})',
                        style: AppTextStyle.title3.of(
                          innerContext,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SpringSwap(
                        child: saved.isEmpty
                            ? Padding(
                                key: const ValueKey('saved-empty'),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Text(
                                  isSpoken
                                      ? '轻点有声专辑封面上的星标，收藏到此处（已登录时同步云端订阅）'
                                      : '轻点歌单或专辑封面上的星标，收藏到这里',
                                  style: AppTextStyle.footnote
                                      .of(innerContext)
                                      .copyWith(
                                        color: innerContext
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
              if (saved.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 14),
                  sliver: SliverList.builder(
                    itemCount: saved.length,
                    itemBuilder: (_, i) => _SavedRow(
                      key: ValueKey('saved-${saved[i].key}'),
                      item: saved[i],
                    ),
                  ),
                ),

              // 3. Logged-in Cloud Playlists (NetEase) or Cloud Subscriptions (Ximalaya)
              if (isPlatformLoggedIn) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 12),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      isSpoken
                          ? '我的订阅 (${cloudCollections.length})'
                          : '网易云歌单 (${cloudCollections.length})',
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
                    child: PlaylistGrid(items: cloudCollections),
                  ),
                ),
              ],

              // 4. Spoken Cloud + Local Listening History (Ximalaya) OR Recent Plays (NetEase)
              if (isSpoken) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            cloudHistory.isNotEmpty
                                ? '云端与本机收听历史 (${spokenHistory.length})'
                                : (spokenHistory.isNotEmpty
                                      ? '收听历史 (${spokenHistory.length})'
                                      : '收听历史'),
                            style: AppTextStyle.title3.of(
                              innerContext,
                              emphasized: true,
                            ),
                          ),
                        ),
                        if (!isPlatformLoggedIn)
                          TonalButton(
                            key: const ValueKey('xm-history-login-btn'),
                            size: TonalButtonSize.compact,
                            label: '登录同步云端',
                            onPressed: () => XimalayaLoginSheet.show(context),
                          )
                        else ...[
                          TonalButton(
                            key: const ValueKey('xm-history-sync-btn'),
                            size: TonalButtonSize.compact,
                            glyph: AppGlyphs.refresh,
                            label: '同步',
                            onPressed: () => unawaited(
                              ref
                                  .refresh(ximalayaCloudHistoryProvider.future)
                                  .then((_) {}),
                            ),
                          ),
                          if (recentTracks.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            TonalButton(
                              size: TonalButtonSize.compact,
                              label: '清空本机',
                              onPressed: () => controller.clearRecentPlays(
                                platform: platform,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
                if (spokenHistory.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                    sliver: SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          isPlatformLoggedIn
                              ? '暂无喜马拉雅收听记录，收听节目后将自动同步进度与断点'
                              : '登录喜马拉雅账号即可拉取手机端/网页端的历史收听记录与断点',
                          style: AppTextStyle.footnote
                              .of(innerContext)
                              .copyWith(
                                color: innerContext
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                    sliver: SuperSliverList(
                      extentEstimation: (index, _) => 68.0,
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final item = spokenHistory[index];
                        final t = item.track;
                        final isCurrent = playback.currentTrack == t;
                        final cs = context.colorScheme;
                        final progressRatio = item.completed ? 1.0 : item.ratio;
                        return TrackMenu(
                          track: t,
                          child: PressSurface(
                            key: ValueKey('xm-history-${t.id}'),
                            fill: isCurrent
                                ? cs.primary.withValues(alpha: 0.10)
                                : Colors.transparent,
                            shape: AppShape.all(FlowRadius.row),
                            onPressed: () => controller.resumeSpokenEpisode(
                              t,
                              initialPosition: item.resumePosition,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: FlowGeometry.rowInset,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  TrackArtwork(
                                    track: t,
                                    current: isCurrent,
                                    radius: FlowRadius.thumbnail,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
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
                                            ),
                                            if (item.periodLabel != null)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                  left: 6,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1.5,
                                                    ),
                                                decoration: ShapeDecoration(
                                                  color: item.fromCloud
                                                      ? cs.primary.withValues(
                                                          alpha: 0.12,
                                                        )
                                                      : cs.onSurface.withValues(
                                                          alpha: 0.08,
                                                        ),
                                                  shape: AppShape.full,
                                                ),
                                                child: Text(
                                                  item.fromCloud
                                                      ? '云端 · ${item.periodLabel}'
                                                      : item.periodLabel!,
                                                  style: AppTextStyle.caption2
                                                      .of(
                                                        context,
                                                        emphasized: true,
                                                      )
                                                      .copyWith(
                                                        color: item.fromCloud
                                                            ? cs.primary
                                                            : cs.onSurfaceVariant,
                                                      ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if (t.album.name.isNotEmpty)
                                              t.album.name,
                                            item.progressLabel,
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTextStyle.caption1
                                              .of(context)
                                              .copyWith(
                                                color: item.completed
                                                    ? cs.primary.withValues(
                                                        alpha: 0.85,
                                                      )
                                                    : cs.onSurfaceVariant,
                                              ),
                                        ),
                                        if (progressRatio > 0) ...[
                                          const SizedBox(height: 5),
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                            child: SizedBox(
                                              height: 2.5,
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  ColoredBox(
                                                    color: cs.onSurface
                                                        .withValues(alpha: 0.10),
                                                  ),
                                                  FractionallySizedBox(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    widthFactor: progressRatio
                                                        .clamp(0.02, 1.0),
                                                    child: ColoredBox(
                                                      color: cs.primary,
                                                    ),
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
                                    const SizedBox(width: 6),
                                    Tooltip(
                                      message: '查看所属专辑',
                                      child: PressSurface(
                                        key: ValueKey('xm-history-album-${t.id}'),
                                        fill: Colors.transparent,
                                        shape: AppShape.circle,
                                        onPressed: () =>
                                            CollectionDetailPage.openAlbum(
                                              context,
                                              t.album,
                                            ),
                                        child: SizedBox(
                                          width: 34,
                                          height: 34,
                                          child: Center(
                                            child: GlyphIcon(
                                              MusicGlyphs.album,
                                              size: 16,
                                              color: cs.onSurfaceVariant,
                                            ),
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
                      }, childCount: spokenHistory.take(40).length),
                    ),
                  ),
              ] else if (recentTracks.isNotEmpty) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            sync.neteaseCloudSongs.isNotEmpty
                                ? '云端与本机最近播放 (${recentTracks.length})'
                                : '最近听过 (${recentTracks.length})',
                            style: AppTextStyle.title3.of(
                              innerContext,
                              emphasized: true,
                            ),
                          ),
                        ),
                        if (isPlatformLoggedIn)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: TonalButton(
                              key: const ValueKey('ne-history-sync-btn'),
                              size: TonalButtonSize.compact,
                              glyph: AppGlyphs.refresh,
                              label: '同步',
                              onPressed: () => unawaited(
                                ref
                                    .read(recentHistorySyncProvider.notifier)
                                    .syncNetease(),
                              ),
                            ),
                          ),
                        if (localRecentTracks.isNotEmpty)
                          TonalButton(
                            size: TonalButtonSize.compact,
                            label: '清空本机',
                            onPressed: () =>
                                controller.clearRecentPlays(platform: platform),
                          ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                  sliver: SuperSliverList(
                    extentEstimation: (index, _) => 58.0,
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final t = recentTracks[index];
                      final isCurrent = playback.currentTrack == t;
                      final cs = context.colorScheme;
                      return TrackMenu(
                        track: t,
                        child: PressSurface(
                          fill: isCurrent
                              ? cs.primary.withValues(alpha: 0.10)
                              : Colors.transparent,
                          shape: AppShape.all(FlowRadius.row),
                          onPressed: () =>
                              controller.selectTrack(recentTracks, index),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: FlowGeometry.rowInset,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                TrackArtwork(
                                  track: t,
                                  current: isCurrent,
                                  radius: FlowRadius.thumbnail,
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
                                            .of(context, emphasized: true)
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
                                              color: cs.onSurfaceVariant,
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
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }, childCount: recentTracks.take(40).length),
                  ),
                ),
              ] else
                SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
            ],
          );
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
        shape: AppShape.all(FlowRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipOval(
              child: profile?.avatarUrl != null
                  ? MusicArtwork.network(
                      profile!.avatarUrl!,
                      width: 50,
                      height: 50,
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
                onPressed: () =>
                    ref.read(appSettingsProvider.notifier).logout(),
              ),
          ],
        ),
      ),
    );
  }
}

class _XimalayaAccountOpticalCard extends ConsumerWidget {
  const _XimalayaAccountOpticalCard({required this.settings});

  final AppSettingsState settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final profile = settings.ximalayaAccountProfile;

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.card.colorOf(colorScheme),
        shape: AppShape.all(FlowRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipOval(
              child: profile?.avatarUrl != null
                  ? MusicArtwork.network(
                      profile!.avatarUrl!,
                      width: 50,
                      height: 50,
                    )
                  : Container(
                      width: 50,
                      height: 50,
                      color: colorScheme.primary.withValues(alpha: 0.16),
                      child: Center(
                        child: GlyphIcon(
                          MusicGlyphs.volume,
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
                          profile?.nickname ?? '登录喜马拉雅',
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
                            'VIP 会员',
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
                        ? '已同步我的订阅、已购有声书与多端断点续播进度'
                        : '同步你的喜马拉雅订阅专辑、会员权限与云端收听进度',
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
                onPressed: () => XimalayaLoginSheet.show(context),
              )
            else
              TonalButton(
                size: TonalButtonSize.compact,
                label: '退出',
                onPressed: () =>
                    ref.read(appSettingsProvider.notifier).logoutXimalaya(),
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
      radius: FlowRadius.card,
      detailBuilder: (_) => CollectionDetailPage(
        initialTitle: detail.title,
        initialCoverUrl: detail.coverUrl,
        preloadedDetail: detail,
        platform: detail.platform,
      ),
      cardBuilder: (context, open) => LiftedPress(
        child: PressSurface(
          fill: accentColor,
          shape: AppShape.all(FlowRadius.card),
          inkColor: const Color(0x45FFFFFF),
          onPressed: open,
          child: SizedBox(
            height: 84 + MediaQuery.textScalerOf(context).scale(48),
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(FlowRadius.card),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (coverUrl != null && coverUrl!.isNotEmpty)
                    ArtworkHero(
                      child: ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(FlowRadius.card),
                        child: MusicArtwork.network(coverUrl!),
                      ),
                    ),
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

class _SavedRow extends StatelessWidget {
  const _SavedRow({super.key, required this.item});
  final SavedCollection item;

  @override
  Widget build(BuildContext context) {
    final album = item.kind == CollectionKind.album;
    return ZoomCollectionTrigger(
      radius: FlowRadius.thumbnail,
      detailBuilder: (_) => CollectionDetailPage(
        initialTitle: item.title,
        initialSubtitle: item.subtitle,
        initialCoverUrl: item.coverUrl,
        playlistId: album ? null : item.id,
        albumId: album ? item.id : null,
        platform: item.platform,
      ),
      cardBuilder: (context, open) => PressSurface(
        fill: Colors.transparent,
        shape: AppShape.all(FlowRadius.row),
        onPressed: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: 7,
            horizontal: FlowGeometry.rowInset,
          ),
          child: Row(
            spacing: FlowGeometry.gap,
            children: [
              ArtworkHero(
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(FlowRadius.thumbnail),
                  child: MusicArtwork.network(
                    item.coverUrl,
                    width: FlowGeometry.thumb,
                    height: FlowGeometry.thumb,
                    placeholder: ColoredBox(
                      color: SurfaceLevel.card.colorOf(context.colorScheme),
                      child: Center(
                        child: GlyphIcon(
                          album ? MusicGlyphs.album : MusicGlyphs.library,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        item.kind.label,
                        if (item.subtitle.isNotEmpty) item.subtitle,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              const GlyphIcon(AppGlyphs.chevronForward, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
