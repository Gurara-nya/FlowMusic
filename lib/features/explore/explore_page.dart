import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../detail/collection_detail_page.dart';

final hotKeywordsProvider = FutureProvider<List<String>>((ref) async {
  return ref.watch(neteaseClientProvider).fetchHotSearchKeywords();
});

final exploreCategoryPlaylistsProvider =
    FutureProvider.family<List<PlaylistSummary>, String>((ref, category) async {
      return ref
          .watch(neteaseClientProvider)
          .fetchCategoryPlaylists(category: category, limit: 24);
    });

enum _SearchKind { songs, playlists, albums }

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  static const List<String> _categories = [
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
  bool _isSearching = false;
  String? _searchError;
  SearchResultBundle _searchResult = const SearchResultBundle();
  _SearchKind _searchKind = _SearchKind.songs;
  Timer? _debounce;

  void _onSearchQueryChanged(String raw) {
    _debounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _activeQuery = '';
        _isSearching = false;
        _searchError = null;
        _searchResult = const SearchResultBundle();
      });
      return;
    }

    setState(() {
      _activeQuery = q;
      _isSearching = true;
      _searchError = null;
    });

    _debounce = Timer(const Duration(milliseconds: 360), () async {
      try {
        final res = await ref.read(neteaseClientProvider).search(q, limit: 36);
        if (!mounted || _activeQuery != q) return;
        setState(() {
          _searchResult = res;
          _isSearching = false;
        });
      } catch (e) {
        if (!mounted || _activeQuery != q) return;
        setState(() {
          _searchError = e.toString();
          _isSearching = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = ViewScope.sizeOf(context).width;
    final hPad = ((width - 400.0) / 30.0 + 18.0).clamp(18.0, 26.0);
    final hotKeywords = ref.watch(hotKeywordsProvider);

    return Scaffold(
      title: '探索',
      isLoading: _isSearching,
      // PaperBase's signature water-droplet / optical glass search bar morph!
      searchState: AppBarSearchState(
        onSearch: _onSearchQueryChanged,
        onSubmit: ({required back}) {
          if (_activeQuery.isNotEmpty) {
            _onSearchQueryChanged(_activeQuery);
          }
        },
      ),
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

          return SpringSwap(
            resizes: false,
            duration: const Duration(milliseconds: 260),
            child: _activeQuery.isNotEmpty
                ? _buildSearchResults(
                    innerContext,
                    topPad: topPad,
                    bottomPad: bottomPad,
                    hPad: hPad,
                  )
                : _buildDiscoveryBrowse(
                    innerContext,
                    topPad: topPad,
                    bottomPad: bottomPad,
                    hPad: hPad,
                    hotKeywords: hotKeywords,
                  ),
          );
        },
      ),
    );
  }

  Widget _buildDiscoveryBrowse(
    BuildContext context, {
    required double topPad,
    required double bottomPad,
    required double hPad,
    required AsyncValue<List<String>> hotKeywords,
  }) {
    final categoryPlaylists = ref.watch(
      exploreCategoryPlaylistsProvider(_selectedCategory),
    );
    final colorScheme = context.colorScheme;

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
            child: hotKeywords.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (words) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Text(
                    '热门搜索（也可点击右上角放大镜或按 Ctrl+F）',
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  MotionWrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final w in words.take(10))
                        ElasticPress(
                          key: ValueKey(w),
                          child: PressSurface(
                            fill: SurfaceLevel.card.colorOf(colorScheme),
                            shape: AppShape.full,
                            onPressed: () => _onSearchQueryChanged(w),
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

        // Category pills strip
        SliverToBoxAdapter(
          child: SizedBox(
            height: 38,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final selected = cat == _selectedCategory;
                return ElasticPress(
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

        // Category Playlists Responsive Grid (each card uses OpenContainer.zoom!)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 18, hPad, bottomPad),
          sliver: categoryPlaylists.when(
            loading: () => const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: ActivityIndicator.page()),
            ),
            error: (e, _) => SliverToBoxAdapter(
              child: Center(child: Text('加载分类歌单失败：$e')),
            ),
            data: (playlists) => SliverToBoxAdapter(
              child: MotionWrap(
                spacing: 14,
                runSpacing: 18,
                children: [
                  for (final p in playlists)
                    SizedBox(
                      key: ValueKey(p.id),
                      width: 164,
                      height: 224,
                      child: PlaylistZoomCard(playlist: p, width: 164),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchResults(
    BuildContext context, {
    required double topPad,
    required double bottomPad,
    required double hPad,
  }) {
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final colorScheme = context.colorScheme;

    return Column(
      key: const ValueKey('explore_search'),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 10),
          child: Row(
            children: [
              Expanded(
                child: SegmentedControl<_SearchKind>(
                  segments: [
                    (_SearchKind.songs, '单曲 (${_searchResult.tracks.length})'),
                    (
                      _SearchKind.playlists,
                      '歌单 (${_searchResult.playlists.length})',
                    ),
                    (_SearchKind.albums, '专辑 (${_searchResult.albums.length})'),
                  ],
                  value: _searchKind,
                  onChanged: (k) => setState(() => _searchKind = k),
                ),
              ),
              const SizedBox(width: 10),
              TonalButton(
                size: TonalButtonSize.compact,
                label: '返回分类',
                onPressed: () => _onSearchQueryChanged(''),
              ),
            ],
          ),
        ),
        Expanded(
          child: _isSearching
              ? const Center(child: ActivityIndicator.page())
              : _searchError != null
              ? Center(child: Text('搜索出错：$_searchError'))
              : PageStage(
                  index: _searchKind.index,
                  itemCount: 3,
                  axis: Axis.horizontal,
                  pageBuilder: (context, idx, _) => switch (_SearchKind.values[idx]) {
                    _SearchKind.songs => CustomScrollView(
                      physics: const BouncingScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            hPad - 6,
                            4,
                            hPad - 6,
                            bottomPad,
                          ),
                          sliver: SuperSliverList(
                            extentEstimation: (index, _) => 60.0,
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final t = _searchResult.tracks[index];
                                final isCurrent =
                                    playback.currentTrack?.id == t.id;
                                final cover = t.resizedCover(128);
                                return PressSurface(
                                  fill: isCurrent
                                      ? colorScheme.primary.withValues(
                                          alpha: 0.10,
                                        )
                                      : Colors.transparent,
                                  shape: AppShape.all(14),
                                  onPressed: () => controller.playQueue(
                                    _searchResult.tracks,
                                    initialIndex: index,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      children: [
                                        ClipRSuperellipse(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child:
                                              (cover != null &&
                                                  cover.isNotEmpty)
                                              ? Image.network(
                                                  cover,
                                                  width: 46,
                                                  height: 46,
                                                  fit: BoxFit.cover,
                                                )
                                              : Container(
                                                  width: 46,
                                                  height: 46,
                                                  color: colorScheme.primary
                                                      .withValues(alpha: 0.16),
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
                                                      color: colorScheme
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
                                                color: colorScheme
                                                    .onSurfaceVariant,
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
                              childCount: _searchResult.tracks.length,
                            ),
                          ),
                        ),
                      ],
                    ),
                    _SearchKind.playlists => SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
                      child: MotionWrap(
                        spacing: 14,
                        runSpacing: 16,
                        children: [
                          for (final p in _searchResult.playlists)
                            SizedBox(
                              key: ValueKey(p.id),
                              width: 164,
                              height: 224,
                              child: PlaylistZoomCard(playlist: p, width: 164),
                            ),
                        ],
                      ),
                    ),
                    _SearchKind.albums => ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        hPad - 6,
                        6,
                        hPad - 6,
                        bottomPad,
                      ),
                      itemCount: _searchResult.albums.length,
                      itemBuilder: (context, index) {
                        final a = _searchResult.albums[index];
                        final cover = a.resizedCover(160);
                        return ZoomCollectionTrigger(
                          radius: 14,
                          detailBuilder: (_) => CollectionDetailPage(
                            initialTitle: a.name,
                            initialCoverUrl: a.coverUrl,
                            albumId: a.id,
                          ),
                          cardBuilder: (context, open) => PressSurface(
                            fill: Colors.transparent,
                            shape: AppShape.all(14),
                            onPressed: open,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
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
                                            color: colorScheme.primary
                                                .withValues(alpha: 0.16),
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
                                          style: AppTextStyle.subheadline.of(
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
                  },
                ),
        ),
      ],
    );
  }
}
