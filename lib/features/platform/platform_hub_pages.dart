import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/listening_progress.dart';
import '../../core/player/player_controller.dart';
import '../../core/player/recent_history_sync.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import '../explore/explore_page.dart';
import '../home/home_page.dart';
import '../library/library_page.dart';

enum NeteaseHubSection {
  featured('推荐榜单'),
  categories('分类歌单'),
  library('我的音乐库');

  const NeteaseHubSection(this.label);
  final String label;
}

enum XimalayaHubSection {
  featured('精选榜单'),
  bookFinder('分类找书'),
  library('订阅与历史');

  const XimalayaHubSection(this.label);
  final String label;
}

class NeteaseSectionNotifier extends Notifier<NeteaseHubSection> {
  @override
  NeteaseHubSection build() => NeteaseHubSection.featured;

  void select(NeteaseHubSection next) {
    if (state != next) state = next;
  }
}

final neteaseHubSectionProvider =
    NotifierProvider<NeteaseSectionNotifier, NeteaseHubSection>(
      NeteaseSectionNotifier.new,
    );

class XimalayaSectionNotifier extends Notifier<XimalayaHubSection> {
  @override
  XimalayaHubSection build() => XimalayaHubSection.featured;

  void select(XimalayaHubSection next) {
    if (state != next) state = next;
  }
}

final ximalayaHubSectionProvider =
    NotifierProvider<XimalayaSectionNotifier, XimalayaHubSection>(
      XimalayaSectionNotifier.new,
    );

/// Dedicated NetEase Cloud Music tab combining:
/// 0) 推荐榜单  1) 分类歌单  2) 我的音乐库
class NeteaseHubPage extends ConsumerStatefulWidget {
  const NeteaseHubPage({super.key});

  @override
  ConsumerState<NeteaseHubPage> createState() => _NeteaseHubPageState();
}

class _NeteaseHubPageState extends ConsumerState<NeteaseHubPage> {
  final _searchController = MusicPageSearchController();

  Future<void> _refresh() async {
    final section = ref.read(neteaseHubSectionProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    try {
      switch (section) {
        case NeteaseHubSection.featured:
          await Future.wait<Object>([
            ref.refresh(
              dailyRecommendedSongsProvider(MusicPlatformId.netease).future,
            ),
            ref.refresh(
              recommendedPlaylistsProvider(MusicPlatformId.netease).future,
            ),
            ref.refresh(
              officialToplistsProvider(MusicPlatformId.netease).future,
            ),
          ]);
        case NeteaseHubSection.categories:
          await Future.wait<Object>([
            ref.refresh(
              hotKeywordsByCategoryProvider((
                MusicPlatformId.netease,
                '全部',
              )).future,
            ),
            ref.refresh(
              exploreCategoryPlaylistsProvider((
                MusicPlatformId.netease,
                '全部',
                1,
              )).future,
            ),
          ]);
        case NeteaseHubSection.library:
          if (mounted) {
            await refreshPlatformLibrary(
              ref,
              context,
              platform: MusicPlatformId.netease,
              controller: controller,
            );
          }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final section = ref.watch(neteaseHubSectionProvider);
    final sync = ref.watch(recentHistorySyncProvider);
    final songs = ref.watch(
      dailyRecommendedSongsProvider(MusicPlatformId.netease),
    );
    final lists = ref.watch(
      recommendedPlaylistsProvider(MusicPlatformId.netease),
    );
    final charts = ref.watch(officialToplistsProvider(MusicPlatformId.netease));

    return MusicPage(
      title: '网易云',
      hasSources: false,
      searchController: _searchController,
      isLoading:
          sync.isSyncingNetease ||
          songs.isRefreshing ||
          lists.isRefreshing ||
          charts.isRefreshing,
      onRefresh: _refresh,
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;
          final hPad = innerContext.listInsets.margin;

          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, topPad + 6, hPad, 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: ChoiceBar<NeteaseHubSection>(
                    key: const ValueKey('netease-hub-segments'),
                    segments: [
                      for (final s in NeteaseHubSection.values) (s, s.label),
                    ],
                    value: section,
                    onChanged: ref
                        .read(neteaseHubSectionProvider.notifier)
                        .select,
                  ),
                ),
              ),
              Expanded(
                child: PageStage(
                  index: section.index,
                  itemCount: NeteaseHubSection.values.length,
                  axis: Axis.horizontal,
                  distance: 22,
                  retainDuringTransition: (_, entering) => !entering,
                  pageBuilder: (context, index, active) => TickerMode(
                    enabled: active,
                    child: ExcludeFocus(
                      excluding: !active,
                      child: switch (NeteaseHubSection.values[index]) {
                        NeteaseHubSection.featured => PlatformFeaturedBody(
                          platform: MusicPlatformId.netease,
                          topPad: 4,
                          bottomPad: bottomPad,
                          onRefresh: _refresh,
                        ),
                        NeteaseHubSection.categories => DiscoveryBrowseBody(
                          topPad: 0,
                          bottomPad: bottomPad,
                          onTriggerSearch: _searchController.search,
                        ),
                        NeteaseHubSection.library => LibraryBody(
                          topPad: 0,
                          bottomPad: bottomPad,
                        ),
                      },
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Dedicated Ximalaya audiobook & podcast tab combining:
/// 0) 精选榜单  1) 分类找书  2) 订阅与历史
class XimalayaHubPage extends ConsumerStatefulWidget {
  const XimalayaHubPage({super.key});

  @override
  ConsumerState<XimalayaHubPage> createState() => _XimalayaHubPageState();
}

class _XimalayaHubPageState extends ConsumerState<XimalayaHubPage> {
  final _searchController = MusicPageSearchController();
  int _lastConsumedNonce = 0;

  Future<void> _refresh() async {
    final section = ref.read(ximalayaHubSectionProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    try {
      switch (section) {
        case XimalayaHubSection.featured:
          await Future.wait<Object>([
            ref.refresh(
              dailyRecommendedSongsProvider(MusicPlatformId.ximalaya).future,
            ),
            ref.refresh(xmGuessPlaylistsProvider(1).future),
            ref.refresh(xmCuratedChannelsProvider.future),
            if (ref.read(appSettingsProvider).isXimalayaLoggedIn)
              ref.refresh(ximalayaCloudHistoryProvider.future),
          ]);
          if (ref.read(appSettingsProvider).isXimalayaLoggedIn) {
            unawaited(
              ref.read(recentHistorySyncProvider.notifier).syncXimalaya(),
            );
          }
        case XimalayaHubSection.bookFinder:
          await ref
              .refresh(
                hotKeywordsByCategoryProvider((
                  MusicPlatformId.ximalaya,
                  '全部',
                )).future,
              )
              .then((_) {});
        case XimalayaHubSection.library:
          if (mounted) {
            await refreshPlatformLibrary(
              ref,
              context,
              platform: MusicPlatformId.ximalaya,
              controller: controller,
            );
          }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(exploreNavigationIntentProvider, (_, next) {
      if (next == null || next.nonce == _lastConsumedNonce) return;
      _lastConsumedNonce = next.nonce;
      if (next.searchQuery case final q?) {
        _searchController.search(q);
      } else if (next.category != null) {
        ref
            .read(ximalayaHubSectionProvider.notifier)
            .select(XimalayaHubSection.bookFinder);
      }
    });

    final section = ref.watch(ximalayaHubSectionProvider);
    final sync = ref.watch(recentHistorySyncProvider);
    final songs = ref.watch(
      dailyRecommendedSongsProvider(MusicPlatformId.ximalaya),
    );
    final channels = ref.watch(xmCuratedChannelsProvider);

    return MusicPage(
      title: '喜马拉雅',
      hasSources: false,
      searchController: _searchController,
      isLoading:
          sync.isSyncingXimalaya || songs.isRefreshing || channels.isRefreshing,
      onRefresh: _refresh,
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;
          final hPad = innerContext.listInsets.margin;

          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, topPad + 6, hPad, 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: ChoiceBar<XimalayaHubSection>(
                    key: const ValueKey('ximalaya-hub-segments'),
                    segments: [
                      for (final s in XimalayaHubSection.values) (s, s.label),
                    ],
                    value: section,
                    onChanged: ref
                        .read(ximalayaHubSectionProvider.notifier)
                        .select,
                  ),
                ),
              ),
              Expanded(
                child: PageStage(
                  index: section.index,
                  itemCount: XimalayaHubSection.values.length,
                  axis: Axis.horizontal,
                  distance: 22,
                  retainDuringTransition: (_, entering) => !entering,
                  pageBuilder: (context, index, active) => TickerMode(
                    enabled: active,
                    child: ExcludeFocus(
                      excluding: !active,
                      child: switch (XimalayaHubSection.values[index]) {
                        XimalayaHubSection.featured => PlatformFeaturedBody(
                          platform: MusicPlatformId.ximalaya,
                          topPad: 4,
                          bottomPad: bottomPad,
                          onRefresh: _refresh,
                        ),
                        XimalayaHubSection.bookFinder => DiscoveryBrowseBody(
                          topPad: 0,
                          bottomPad: bottomPad,
                          onTriggerSearch: _searchController.search,
                        ),
                        XimalayaHubSection.library => LibraryBody(
                          topPad: 0,
                          bottomPad: bottomPad,
                        ),
                      },
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
