import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../core/spoken/source.dart';
import '../../core/spoken/ximalaya_site.dart';
import '../../ui/ui.dart';
import '../../widgets/track_menu.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../detail/collection_detail_page.dart';
import '../spoken/source_title.dart';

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
  int _queryToken = 0;
  String? _displayedQuery;
  bool _isSearching = false;
  String? _searchError;
  SearchResultBundle _searchResult = const SearchResultBundle();
  _SearchKind _searchKind = _SearchKind.songs;
  Timer? _debounce;

  bool get _searchSpoken =>
      !widget.hasSources &&
      !widget.startInSearch &&
      ref.read(flowSourceProvider) == FlowSource.spoken;

  void _sendToSpoken() {
    if (_activeQuery.isEmpty) return;
    FocusScope.of(context).unfocus();
    ref.read(spokenWindowProvider.notifier).open(XmSite.search(_activeQuery));
  }

  void _onSearchQueryChanged(String raw, {bool immediately = false}) {
    _debounce?.cancel();
    final token = ++_queryToken;
    final q = raw.trim();
    final starting = _activeQuery.isEmpty && q.isNotEmpty;
    setState(() {
      _activeQuery = q;
      _searchError = null;
      _isSearching = q.isNotEmpty && !_searchSpoken;
      if (starting) {
        _searchKind = _SearchKind.songs;
        _displayedQuery = null;
        _searchResult = const SearchResultBundle();
      }
    });
    if (q.isEmpty) return;
    if (_searchSpoken) {
      if (immediately) _sendToSpoken();
      return;
    }
    if (immediately) {
      unawaited(_resolveSearch(q, token));
    } else {
      _debounce = Timer(
        const Duration(milliseconds: 280),
        () => _resolveSearch(q, token),
      );
    }
  }

  Future<void> _resolveSearch(String q, int token) async {
    try {
      final result = await ref.read(neteaseClientProvider).search(q, limit: 36);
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
    setState(() => _refreshing = true);
    try {
      if (widget.onRefresh case final refresh?) {
        await refresh();
      } else {
        await Future.wait<Object>([
          ref.refresh(hotKeywordsProvider.future),
          ref.refresh(
            exploreCategoryPlaylistsProvider(_selectedCategory).future,
          ),
        ]);
      }
    } catch (_) {
      if (mounted) {
        BannerHost.maybeOf(context)
            ?.show('刷新失败，请稍后重试', level: BannerLevel.warning);
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spoken =
        !widget.hasSources &&
        !widget.startInSearch &&
        ref.watch(flowSourceProvider) == FlowSource.spoken;
    final refresh = IconButtonData(
      glyph: AppGlyphs.refresh,
      tooltip: '刷新',
      onPressed: _refresh,
    );
    final hPad = context.listInsets.margin;
    final hot = widget.body == null ? ref.watch(hotKeywordsProvider) : null;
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
                          topPad: top,
                          bottomPad: bottom,
                          hPad: hPad,
                          hotKeywords: hot!,
                        ))
                  : spoken
                  ? SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        hPad,
                        top + 14,
                        hPad,
                        bottom,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: TonalButton(
                          key: const ValueKey('send-spoken-search'),
                          label: '在喜马拉雅搜索',
                          onPressed: _sendToSpoken,
                        ),
                      ),
                    )
                  : _buildSearchResults(
                      innerContext,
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
              itemCount: _categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final selected = cat == _selectedCategory;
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

        // Category Playlists Responsive Grid (each card uses OpenContainer.zoom!)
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
                error: (e, _) => Center(child: Text('加载分类歌单失败：$e')),
                data: (playlists) => PlaylistGrid(
                  key: ValueKey(_selectedCategory),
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
    required double topPad,
    required double bottomPad,
    required double hPad,
  }) {
    // A departing sliver keeps the same immutable snapshot while the next
    // query arrives. Its builders cannot index into the replacement list.
    final result = _searchResult;
    final playback = ref.watch(libraryPresentationProvider);
    final cramped =
        MediaQuery.sizeOf(context).width < 395 ||
        MediaQuery.textScalerOf(context).scale(16) > 18;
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
                child: ChoiceBar<_SearchKind>(
                  segments: [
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
                  ],
                  value: _searchKind,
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
                    key: ValueKey(_displayedQuery),
                    index: _searchKind.index,
                    itemCount: 3,
                    axis: Axis.horizontal,
                    pageBuilder: (context, idx, _) => switch (_SearchKind
                        .values[idx]) {
                      _SearchKind.songs => CustomScrollView(
                        physics: const BouncingScrollPhysics(),
                        slivers: [
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              hPad,
                              4,
                              hPad,
                              bottomPad,
                            ),
                            sliver: SuperSliverList(
                              extentEstimation: (index, _) => 60.0,
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                final t = result.tracks[index];
                                final isCurrent =
                                    playback.currentTrack?.id == t.id;
                                return TrackMenu(
                                  track: t,
                                  child: PressSurface(
                                    fill: isCurrent
                                        ? colorScheme.primary.withValues(
                                            alpha: 0.10,
                                          )
                                        : Colors.transparent,
                                    shape: AppShape.all(FlowRadius.row),
                                    onPressed: () => controller.selectTrack(
                                      result.tracks,
                                      index,
                                    ),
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
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  t.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppTextStyle
                                                      .subheadline
                                                      .of(
                                                        context,
                                                        emphasized: true,
                                                      )
                                                      .copyWith(
                                                        color: isCurrent
                                                            ? colorScheme
                                                                  .primary
                                                            : null,
                                                      ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '${t.artistNames} · ${t.album.name}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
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
                      ),
                      _SearchKind.playlists => SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
                        child: PlaylistGrid(items: result.playlists),
                      ),
                      _SearchKind.albums => ListView.builder(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(hPad, 6, hPad, bottomPad),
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
                                            (cover != null && cover.isNotEmpty)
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
        ),
      ],
    );
  }
}
