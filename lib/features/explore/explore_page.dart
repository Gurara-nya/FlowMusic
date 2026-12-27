import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/providers/ximalaya_client.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/source_title.dart';
import '../../widgets/track_menu.dart';
import '../detail/collection_detail_page.dart';

final hotKeywordsProvider =
    FutureProvider.family<List<String>, MusicPlatformId>((ref, platform) async {
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchHotSearchKeywords();
    });

final exploreCategoryPlaylistsProvider =
    FutureProvider.family<List<PlaylistSummary>, (MusicPlatformId, String)>((
      ref,
      arg,
    ) async {
      final (platform, category) = arg;
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchCategoryPlaylists(category: category, limit: 24);
    });

enum _SearchKind { songs, playlists, albums }

class ExplorePage extends StatelessWidget {
  const ExplorePage({super.key});

  @override
  Widget build(BuildContext context) => const MusicPage.explore();
}

/// The same field and results stay inside the current tab. Its scroll tree
/// remains mounted under search, including during a quick close and reopen.
class MusicPage extends ConsumerStatefulWidget {
  const MusicPage({
    super.key,
    required this.title,
    required Widget this.body,
    required Future<void> Function() this.onRefresh,
    this.isLoading = false,
    this.startInSearch = false,
    this.hasSources = true,
  });

  const MusicPage.explore({super.key, this.startInSearch = false})
    : hasSources = !startInSearch,
      title = '探索',
      body = null,
      onRefresh = null,
      isLoading = false;

  final bool hasSources;
  final bool startInSearch;
  final String title;
  final Widget? body;
  final Future<void> Function()? onRefresh;
  final bool isLoading;
  @override
  ConsumerState<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends ConsumerState<MusicPage> {
  static const List<String> _neteaseCategories = [
    '全部',
    '华语',
    '流行',
    '摇滚',
    '民谣',
    '电子',
    'ACG',
    '轻音乐',
    '影视原声',
  ];

  String _selectedCategory = '全部';
  String _activeQuery = '';
  int _queryToken = 0;
  String? _displayedQuery;
  bool _isSearching = false;
  String? _searchError;
  SearchResultBundle _searchResult = const SearchResultBundle();
  _SearchKind _searchKind = _SearchKind.songs;
  Timer? _debounce;

  List<String> _categoriesFor(MusicPlatformId platform) =>
      platform == MusicPlatformId.ximalaya
      ? XimalayaClient.exploreCategories
      : _neteaseCategories;

  void _onSearchQueryChanged(String raw, {bool immediately = false}) {
    _debounce?.cancel();
    final token = ++_queryToken;
    final q = raw.trim();
    final starting = _activeQuery.isEmpty && q.isNotEmpty;
    final platform = ref.read(browsePlatformProvider);
    setState(() {
      _activeQuery = q;
      _searchError = null;
      _isSearching = q.isNotEmpty;
      if (starting) {
        _searchKind = platform == MusicPlatformId.ximalaya
            ? _SearchKind.playlists
            : _SearchKind.songs;
        _displayedQuery = null;
        _searchResult = const SearchResultBundle();
      }
    });
    if (q.isEmpty) return;
    if (immediately) {
      unawaited(_resolveSearch(q, token, platform));
    } else {
      _debounce = Timer(
        const Duration(milliseconds: 280),
        () => _resolveSearch(q, token, platform),
      );
    }
  }

  Future<void> _resolveSearch(
    String q,
    int token,
    MusicPlatformId platform,
  ) async {
    try {
      final result = await ref
          .read(musicProviderByIdProvider(platform))
          .search(q, limit: 36);
      if (!mounted || token != _queryToken) return;
      setState(() {
        _displayedQuery = q;
        _searchResult = result;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted || token != _queryToken) return;
      setState(() {
        _searchError = e.toString();
        _isSearching = false;
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    if (_activeQuery.isNotEmpty) {
      _onSearchQueryChanged(_activeQuery, immediately: true);
      return;
    }
    final platform = ref.read(browsePlatformProvider);
    final categories = _categoriesFor(platform);
    final category = categories.contains(_selectedCategory)
        ? _selectedCategory
        : categories.first;
    setState(() => _refreshing = true);
    try {
      if (widget.onRefresh case final refresh?) {
        await refresh();
      } else {
        await Future.wait<Object>([
          ref.refresh(hotKeywordsProvider(platform).future),
          ref.refresh(
            exploreCategoryPlaylistsProvider((platform, category)).future,
          ),
        ]);
      }
    } catch (_) {
      if (mounted) {
        BannerHost.maybeOf(
          context,
        )?.show('刷新失败，请稍后重试', level: BannerLevel.warning);
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = ref.watch(browsePlatformProvider);
    final refresh = IconButtonData(
      glyph: AppGlyphs.refresh,
      tooltip: '刷新',
      onPressed: _refresh,
    );
    final hPad = context.listInsets.margin;
    final hot = widget.body == null
        ? ref.watch(hotKeywordsProvider(platform))
        : null;
    return Scaffold(
      title: _activeQuery.isEmpty ? widget.title : '“$_activeQuery”',
      titleWidget: widget.hasSources ? SourceTitle(widget.title) : null,
      isLoading: _isSearching || _refreshing || widget.isLoading,
      searchInBar: true,
      startInSearch: widget.startInSearch,
      searchState: AppBarSearchState(
        onSearch: _onSearchQueryChanged,
        onSubmit: ({required back}) {
          if (_activeQuery.isNotEmpty) {
            _onSearchQueryChanged(_activeQuery, immediately: true);
          }
        },
      ),
      iconActions: [refresh],
      searchActions: [refresh],
      body: Builder(
        builder: (innerContext) {
          final top = innerContext.contentTopPadding;
          final bottom = BottomInsetScope.of(innerContext) + 28;
          return PageStage(
            index: _activeQuery.isEmpty ? 0 : 1,
            itemCount: 2,
            distance: 16,
            axis: Axis.vertical,
            pageBuilder: (context, index, active) => TickerMode(
              enabled: active,
              child: index == 0
                  ? (widget.body ??
                        _buildDiscoveryBrowse(
                          innerContext,
                          platform: platform,
                          topPad: top,
                          bottomPad: bottom,
                          hPad: hPad,
                          hotKeywords: hot!,
                        ))
                  : _buildSearchResults(
                      innerContext,
                      platform: platform,
                      topPad: top,
                      bottomPad: bottom,
                      hPad: hPad,
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDiscoveryBrowse(
    BuildContext context, {
    required MusicPlatformId platform,
    required double topPad,
    required double bottomPad,
    required double hPad,
    required AsyncValue<List<String>> hotKeywords,
  }) {
    final categories = _categoriesFor(platform);
    final activeCategory = categories.contains(_selectedCategory)
        ? _selectedCategory
        : categories.first;
    final categoryPlaylists = ref.watch(
      exploreCategoryPlaylistsProvider((platform, activeCategory)),
    );
    final colorScheme = context.colorScheme;
    final isSpoken = platform == MusicPlatformId.ximalaya;

    return CustomScrollView(
      key: const ValueKey('explore_browse'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        // Hot search keyword optical pills
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 16),
          sliver: SliverToBoxAdapter(
            child: SpringSwap(
              child: hotKeywords.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (words) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Text(
                      '热门搜索',
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    MotionWrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final w in words.take(10))
                          LiftedPress(
                            key: ValueKey(w),
                            child: PressSurface(
                              fill: SurfaceLevel.card.colorOf(colorScheme),
                              shape: AppShape.full,
                              onPressed: () =>
                                  _onSearchQueryChanged(w, immediately: true),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 7,
                                ),
                                child: Text(
                                  w,
                                  style: AppTextStyle.footnote.of(
                                    context,
                                    emphasized: true,
                                  ),
                                ),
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

        // Category pills strip
        SliverToBoxAdapter(
          child: SizedBox(
            height: 18 + MediaQuery.textScalerOf(context).scale(20),
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = categories[index];
                final selected = cat == activeCategory;
                return LiftedPress(
                  child: PressSurface(
                    fill: selected
                        ? colorScheme.primary
                        : SurfaceLevel.card.colorOf(colorScheme),
                    shape: AppShape.full,
                    onPressed: () => setState(() => _selectedCategory = cat),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 8,
                      ),
                      child: Center(
                        child: Text(
                          cat,
                          style: AppTextStyle.footnote
                              .of(context, emphasized: true)
                              .copyWith(
                                color: selected
                                    ? colorScheme.onPrimary
                                    : colorScheme.onSurface,
                              ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        // Category Playlists / Albums Responsive Grid (each card uses OpenContainer.zoom!)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 18, hPad, bottomPad),
          sliver: SliverToBoxAdapter(
            child: SpringSwap(
              fadeThrough: true,
              child: categoryPlaylists.when(
                loading: () => const Padding(
                  padding: EdgeInsets.only(top: 42),
                  child: Center(child: ActivityIndicator.page()),
                ),
                error: (e, _) => Center(
                  child: Text('加载分类${isSpoken ? "专辑" : "歌单"}失败：$e'),
                ),
                data: (playlists) => PlaylistGrid(
                  key: ValueKey((platform, activeCategory)),
                  items: playlists,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchResults(
    BuildContext context, {
    required MusicPlatformId platform,
    required double topPad,
    required double bottomPad,
    required double hPad,
  }) {
    final result = _searchResult;
    final playback = ref.watch(libraryPresentationProvider);
    final cramped =
        MediaQuery.sizeOf(context).width < 395 ||
        MediaQuery.textScalerOf(context).scale(16) > 18;
    final controller = ref.read(playerControllerProvider.notifier);
    final colorScheme = context.colorScheme;
    final isSpoken = platform == MusicPlatformId.ximalaya;

    final effectiveKind = isSpoken && _searchKind == _SearchKind.albums
        ? _SearchKind.playlists
        : _searchKind;

    final segments = isSpoken
        ? <(_SearchKind, String)>[
            (
              _SearchKind.playlists,
              cramped ? '专辑' : '专辑 (${result.playlists.length})',
            ),
            (
              _SearchKind.songs,
              cramped ? '声音' : '声音 (${result.tracks.length})',
            ),
          ]
        : <(_SearchKind, String)>[
            (
              _SearchKind.songs,
              cramped ? '单曲' : '单曲 (${result.tracks.length})',
            ),
            (
              _SearchKind.playlists,
              cramped ? '歌单' : '歌单 (${result.playlists.length})',
            ),
            (
              _SearchKind.albums,
              cramped ? '专辑' : '专辑 (${result.albums.length})',
            ),
          ];

    final stageIndex = isSpoken
        ? (effectiveKind == _SearchKind.songs ? 1 : 0)
        : effectiveKind.index;

    Widget buildTrackList() => CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 60.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              final t = result.tracks[index];
              final isCurrent = playback.currentTrack == t;
              return TrackMenu(
                track: t,
                child: PressSurface(
                  fill: isCurrent
                      ? colorScheme.primary.withValues(alpha: 0.10)
                      : Colors.transparent,
                  shape: AppShape.all(FlowRadius.row),
                  onPressed: () => controller.selectTrack(result.tracks, index),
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
                          side: FlowGeometry.thumb,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.subheadline
                                    .of(context, emphasized: true)
                                    .copyWith(
                                      color: isCurrent
                                          ? colorScheme.primary
                                          : null,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${t.artistNames} · ${t.album.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        if (t.accessBadge case final badge?)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: ShapeDecoration(
                              shape: RoundedSuperellipseBorder(
                                borderRadius: AppRadius.all(4),
                                side: BorderSide(
                                  color: colorScheme.primary.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                              ),
                            ),
                            child: Text(
                              badge,
                              style: AppTextStyle.caption2
                                  .of(context, emphasized: true)
                                  .copyWith(color: colorScheme.primary),
                            ),
                          ),
                        Text(
                          t.formattedDuration,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(
                                color: colorScheme.onSurfaceVariant,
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
            }, childCount: result.tracks.length),
          ),
        ),
      ],
    );

    Widget buildPlaylistGrid() => SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
      child: PlaylistGrid(items: result.playlists),
    );

    return Column(
      key: const ValueKey('explore_search'),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 10),
          child: Row(
            children: [
              Expanded(
                child: ChoiceBar<_SearchKind>(
                  segments: segments,
                  value: effectiveKind,
                  onChanged: (k) => setState(() => _searchKind = k),
                ),
              ),
              const SizedBox(width: 10),
              TonalButton(
                size: TonalButtonSize.compact,
                label: widget.body == null ? '返回分类' : '返回',
                onPressed: () {
                  context
                      .findAncestorStateOfType<ScaffoldState>()
                      ?.handleExitSearching();
                  if (_activeQuery.isNotEmpty) _onSearchQueryChanged('');
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: SpringSwap(
            resizes: false,
            fadeThrough: true,
            child: _searchError != null
                ? Center(
                    key: const ValueKey('search-error'),
                    child: Text('搜索出错：$_searchError'),
                  )
                : _displayedQuery == null
                ? const Center(
                    key: ValueKey('search-loading'),
                    child: ActivityIndicator.page(),
                  )
                : PageStage(
                    key: ValueKey((platform, _displayedQuery)),
                    index: stageIndex,
                    itemCount: isSpoken ? 2 : 3,
                    axis: Axis.horizontal,
                    pageBuilder: (context, idx, _) {
                      if (isSpoken) {
                        return idx == 0
                            ? buildPlaylistGrid()
                            : buildTrackList();
                      }
                      return switch (_SearchKind.values[idx]) {
                        _SearchKind.songs => buildTrackList(),
                        _SearchKind.playlists => buildPlaylistGrid(),
                        _SearchKind.albums => ListView.builder(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            6,
                            hPad,
                            bottomPad,
                          ),
                          itemCount: result.albums.length,
                          itemBuilder: (context, index) {
                            final a = result.albums[index];
                            final cover = a.resizedCover(512);
                            return ZoomCollectionTrigger(
                              radius: FlowRadius.row,
                              detailBuilder: (_) => CollectionDetailPage(
                                initialTitle: a.name,
                                initialCoverUrl: a.coverUrl,
                                albumId: a.id,
                                platform: a.platform,
                              ),
                              cardBuilder: (context, open) => PressSurface(
                                fill: Colors.transparent,
                                shape: AppShape.all(FlowRadius.row),
                                onPressed: open,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: FlowGeometry.rowInset,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      ArtworkHero(
                                        child: ClipRSuperellipse(
                                          borderRadius: BorderRadius.circular(
                                            FlowRadius.thumbnail,
                                          ),
                                          child:
                                              (cover != null &&
                                                  cover.isNotEmpty)
                                              ? MusicArtwork.network(
                                                  cover,
                                                  width: FlowGeometry.thumb,
                                                  height: FlowGeometry.thumb,
                                                )
                                              : Container(
                                                  width: FlowGeometry.thumb,
                                                  height: FlowGeometry.thumb,
                                                  color: colorScheme.primary
                                                      .withValues(alpha: 0.16),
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
                                              a.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTextStyle.subheadline
                                                  .of(
                                                    context,
                                                    emphasized: true,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              a.artistName ?? '专辑',
                                              style: AppTextStyle.caption1
                                                  .of(context)
                                                  .copyWith(
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      GlyphIcon(
                                        AppGlyphs.chevronForward,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      };
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
