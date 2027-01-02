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
import '../../widgets/expandable_text_card.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/source_title.dart';
import '../../widgets/track_menu.dart';
import '../detail/anchor_detail_page.dart';
import '../detail/collection_detail_page.dart';

/// Cross-tab navigation request targeting [ExplorePage] (for example,
/// tapping "更多" on a Home curated channel or tapping an album tag chip).
@immutable
class ExploreNavigationIntent {
  const ExploreNavigationIntent({
    required this.nonce,
    this.category,
    this.searchQuery,
  });

  final int nonce;
  final String? category;
  final String? searchQuery;
}

class ExploreIntentNotifier extends Notifier<ExploreNavigationIntent?> {
  int _seq = 0;

  @override
  ExploreNavigationIntent? build() => null;

  void openCategory(String category) {
    state = ExploreNavigationIntent(nonce: ++_seq, category: category);
  }

  void openSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    state = ExploreNavigationIntent(nonce: ++_seq, searchQuery: trimmed);
  }
}

final exploreNavigationIntentProvider =
    NotifierProvider<ExploreIntentNotifier, ExploreNavigationIntent?>(
      ExploreIntentNotifier.new,
    );

final hotKeywordsProvider =
    FutureProvider.family<List<String>, MusicPlatformId>((ref, platform) async {
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchHotSearchKeywords();
    });

final hotKeywordsByCategoryProvider =
    FutureProvider.family<List<String>, (MusicPlatformId, String)>((
      ref,
      arg,
    ) async {
      final (platform, category) = arg;
      final provider = ref.watch(musicProviderByIdProvider(platform));
      if (provider is XimalayaClient) {
        return provider.fetchHotSearchKeywordsForCategory(category);
      }
      return provider.fetchHotSearchKeywords();
    });

final exploreCategoryPlaylistsProvider =
    FutureProvider.family<List<PlaylistSummary>, (MusicPlatformId, String, int)>((
      ref,
      arg,
    ) async {
      final (platform, category, sort) = arg;
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchSortedCategoryPlaylists(
            category: category,
            limit: 24,
            sort: sort,
          );
    });

final ximalayaCategoryMetadataProvider =
    FutureProvider.family<XimalayaCategoryMetadata?, (String, String)>((
      ref,
      arg,
    ) async {
      final (category, subcategoryCode) = arg;
      if (category == '全部') return null;
      final provider = ref.watch(
        musicProviderByIdProvider(MusicPlatformId.ximalaya),
      );
      if (provider is XimalayaClient) {
        return provider.fetchCategoryMetadata(
          category,
          subcategoryCode: subcategoryCode,
        );
      }
      return null;
    });

enum _SearchKind { songs, playlists, albums, anchors }

enum _DualSearchTab { all, netease, ximalaya }

class ExplorePage extends StatelessWidget {
  const ExplorePage({super.key});

  @override
  Widget build(BuildContext context) => const MusicPage.explore();
}

/// Reusable category & book-finder discovery body that can be mounted either
/// inside standalone [ExplorePage] or inside a dedicated platform hub tab.
class DiscoveryBrowseBody extends StatelessWidget {
  const DiscoveryBrowseBody({
    super.key,
    required this.topPad,
    required this.bottomPad,
    this.onTriggerSearch,
  });

  final double topPad;
  final double bottomPad;
  final ValueChanged<String>? onTriggerSearch;

  @override
  Widget build(BuildContext context) => _EmbeddedDiscoveryBrowse(
    topPad: topPad,
    bottomPad: bottomPad,
    onTriggerSearch: onTriggerSearch,
  );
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
    this.hasSources = false,
    this.dualSearch = false,
    this.searchController,
  });

  const MusicPage.explore({super.key, this.startInSearch = false})
    : hasSources = false,
      dualSearch = false,
      searchController = null,
      title = '探索',
      body = null,
      onRefresh = null,
      isLoading = false;

  final bool hasSources;
  final bool dualSearch;
  final bool startInSearch;
  final String title;
  final Widget? body;
  final Future<void> Function()? onRefresh;
  final bool isLoading;
  final MusicPageSearchController? searchController;
  @override
  ConsumerState<MusicPage> createState() => _MusicPageState();
}

/// Allows child sub-tabs (such as hot-keyword pills inside a platform hub)
/// to trigger the parent [MusicPage]'s in-bar search smoothly.
class MusicPageSearchController {
  _MusicPageState? _state;

  void search(String query) {
    _state?._triggerExternalSearch(query);
  }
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
  static const int _xmPageSize = 24;
  static const int _searchPageSize = 30;

  final _browseScroll = ScrollController();

  String _selectedCategory = '全部';
  String _selectedSubcategory = '';
  final Map<int, int> _selectedMeta = {};
  int _selectedSort = 1;

  // Ximalaya paginated book-finder state
  List<PlaylistSummary> _xmAlbums = const [];
  Object _xmDisplayedKey = 'init';
  int _xmTotalCount = 0;
  int _xmPage = 1;
  bool _xmHasMore = false;
  bool _xmLoadingFirst = false;
  bool _xmLoadingMore = false;
  String? _xmBrowseError;
  int _xmBrowseToken = 0;

  // Search + advanced book-finder search state
  String _activeQuery = '';
  int _queryToken = 0;
  int _suggestToken = 0;
  String? _displayedQuery;
  XimalayaSearchFilter _displayedSearchFilter = const XimalayaSearchFilter();
  bool _isSearching = false;
  bool _searchLoadingMore = false;
  bool _searchHasMore = false;
  int _searchPage = 1;
  String? _searchError;
  SearchResultBundle _searchResult = const SearchResultBundle();
  SearchResultBundle _dualXmSearchResult = const SearchResultBundle();
  _DualSearchTab _dualSearchTab = _DualSearchTab.all;
  SearchSuggestBundle _suggestions = const SearchSuggestBundle();
  XimalayaSearchFilter _searchFilter = const XimalayaSearchFilter();
  _SearchKind _searchKind = _SearchKind.songs;
  Timer? _debounce;
  Timer? _suggestDebounce;

  int _lastIntentNonce = 0;

  bool get _isExploreRoot => widget.body == null;

  List<String> _categoriesFor(MusicPlatformId platform) =>
      platform == MusicPlatformId.ximalaya
      ? XimalayaClient.exploreCategories
      : _neteaseCategories;

  String get _metaSignature {
    if (_selectedMeta.isEmpty) return '';
    final keys = _selectedMeta.keys.toList()..sort();
    return [for (final k in keys) '${k}_${_selectedMeta[k]}'].join('-');
  }

  @override
  void initState() {
    super.initState();
    widget.searchController?._state = this;
    _browseScroll.addListener(_onBrowseScroll);
    if (_isExploreRoot &&
        ref.read(browsePlatformProvider) == MusicPlatformId.ximalaya) {
      unawaited(_loadXimalayaBrowsePage(reset: true));
    }
  }

  @override
  void didUpdateWidget(covariant MusicPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchController != widget.searchController) {
      if (oldWidget.searchController?._state == this) {
        oldWidget.searchController?._state = null;
      }
      widget.searchController?._state = this;
    }
  }

  @override
  void dispose() {
    if (widget.searchController?._state == this) {
      widget.searchController?._state = null;
    }
    _browseScroll.removeListener(_onBrowseScroll);
    _browseScroll.dispose();
    _debounce?.cancel();
    _suggestDebounce?.cancel();
    super.dispose();
  }

  void _triggerExternalSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _onSearchQueryChanged(trimmed, immediately: true);
  }

  void _onBrowseScroll() {
    if (!_isExploreRoot ||
        ref.read(browsePlatformProvider) != MusicPlatformId.ximalaya) {
      return;
    }
    if (_xmLoadingFirst || _xmLoadingMore || !_xmHasMore) return;
    if (!_browseScroll.hasClients) return;
    final pos = _browseScroll.position;
    if (pos.hasContentDimensions &&
        pos.maxScrollExtent > 0 &&
        pos.pixels >= pos.maxScrollExtent - 340) {
      unawaited(_loadXimalayaBrowsePage(reset: false));
    }
  }

  Future<void> _loadXimalayaBrowsePage({required bool reset}) async {
    if (!_isExploreRoot) return;
    final provider = ref.read(
      musicProviderByIdProvider(MusicPlatformId.ximalaya),
    );
    final token = reset ? ++_xmBrowseToken : _xmBrowseToken;
    final targetPage = reset ? 1 : (_xmPage + 1);

    if (reset) {
      setState(() {
        _xmLoadingFirst = true;
        _xmLoadingMore = false;
        _xmBrowseError = null;
        _xmPage = 1;
      });
    } else {
      if (_xmLoadingMore || !_xmHasMore) return;
      setState(() => _xmLoadingMore = true);
    }

    try {
      final XimalayaCategoryPage pageData;
      if (provider is XimalayaClient) {
        pageData = await provider.fetchFilteredCategoryPage(
          category: _selectedCategory,
          subcategoryCode: _selectedSubcategory,
          metaSelections: Map<int, int>.unmodifiable(_selectedMeta),
          sort: _selectedSort,
          page: targetPage,
          pageSize: _xmPageSize,
        );
      } else {
        final list = await provider.fetchSortedCategoryPlaylists(
          category: _selectedCategory,
          limit: _xmPageSize,
          offset: (targetPage - 1) * _xmPageSize,
          sort: _selectedSort,
        );
        pageData = XimalayaCategoryPage(
          albums: list,
          total: list.length,
          page: targetPage,
          pageSize: _xmPageSize,
        );
      }
      if (!mounted || token != _xmBrowseToken) return;
      if (reset) {
        setState(() {
          _xmAlbums = pageData.albums;
          _xmDisplayedKey = (
            _selectedCategory,
            _selectedSubcategory,
            _selectedSort,
            _metaSignature,
            token,
          );
          _xmTotalCount = pageData.total;
          _xmPage = pageData.page;
          _xmHasMore = pageData.hasMore;
          _xmLoadingFirst = false;
          _xmLoadingMore = false;
        });
      } else {
        final seen = {for (final a in _xmAlbums) a.id};
        final merged = <PlaylistSummary>[
          ..._xmAlbums,
          for (final a in pageData.albums)
            if (seen.add(a.id)) a,
        ];
        setState(() {
          _xmAlbums = merged;
          _xmTotalCount = pageData.total > 0 ? pageData.total : merged.length;
          _xmPage = pageData.page;
          _xmHasMore = pageData.hasMore && pageData.albums.isNotEmpty;
          _xmLoadingMore = false;
        });
      }
    } catch (e) {
      if (!mounted || token != _xmBrowseToken) return;
      setState(() {
        if (reset) {
          _xmBrowseError = e.toString();
          _xmLoadingFirst = false;
        }
        _xmLoadingMore = false;
      });
    }
  }

  void _selectCategory(String category) {
    if (_selectedCategory == category &&
        _selectedSubcategory.isEmpty &&
        _selectedMeta.isEmpty) {
      return;
    }
    setState(() {
      _selectedCategory = category;
      _selectedSubcategory = '';
      _selectedMeta.clear();
    });
    if (ref.read(browsePlatformProvider) == MusicPlatformId.ximalaya) {
      unawaited(_loadXimalayaBrowsePage(reset: true));
    }
  }

  void _selectSubcategory(String subCode) {
    if (_selectedSubcategory == subCode) return;
    setState(() {
      _selectedSubcategory = subCode;
      // Keep universal filters (是否完本 131 / 是否付费 132) if selected; prune group-specific filters
      _selectedMeta.removeWhere((gid, _) => gid != 131 && gid != 132);
    });
    unawaited(_loadXimalayaBrowsePage(reset: true));
  }

  void _toggleMetaOption(int groupId, int optionId) {
    setState(() {
      if (_selectedMeta[groupId] == optionId) {
        _selectedMeta.remove(groupId);
      } else {
        _selectedMeta[groupId] = optionId;
      }
    });
    unawaited(_loadXimalayaBrowsePage(reset: true));
  }

  void _resetBookFilters() {
    if (_selectedSubcategory.isEmpty &&
        _selectedMeta.isEmpty &&
        _selectedSort == 1) {
      return;
    }
    setState(() {
      _selectedSubcategory = '';
      _selectedMeta.clear();
      _selectedSort = 1;
    });
    unawaited(_loadXimalayaBrowsePage(reset: true));
  }

  void _selectSort(int sortId) {
    if (_selectedSort == sortId) return;
    setState(() => _selectedSort = sortId);
    if (ref.read(browsePlatformProvider) == MusicPlatformId.ximalaya) {
      unawaited(_loadXimalayaBrowsePage(reset: true));
    }
  }

  void _consumeNavigationIntent(ExploreNavigationIntent intent) {
    if (!_isExploreRoot || intent.nonce == _lastIntentNonce) return;
    _lastIntentNonce = intent.nonce;
    final platform = ref.read(browsePlatformProvider);
    if (intent.category case final cat?) {
      final cats = _categoriesFor(platform);
      final target = cats.contains(cat) ? cat : '全部';
      if (_activeQuery.isNotEmpty) {
        _onSearchQueryChanged('');
      }
      _selectCategory(target);
      if (_browseScroll.hasClients) {
        _browseScroll.jumpTo(0);
      }
    } else if (intent.searchQuery case final q?) {
      _onSearchQueryChanged(q, immediately: true);
    }
  }

  void _onSearchQueryChanged(String raw, {bool immediately = false}) {
    _debounce?.cancel();
    _suggestDebounce?.cancel();
    final token = ++_queryToken;
    final sToken = ++_suggestToken;
    final q = raw.trim();
    final starting = _activeQuery.isEmpty && q.isNotEmpty;
    final platform = ref.read(browsePlatformProvider);
    setState(() {
      _activeQuery = q;
      _searchError = null;
      _isSearching = q.isNotEmpty;
      _searchPage = 1;
      _searchLoadingMore = false;
      _searchHasMore = false;
      if (q.isEmpty) {
        _suggestions = const SearchSuggestBundle();
        _searchFilter = const XimalayaSearchFilter();
      }
      if (starting) {
        _searchKind = platform == MusicPlatformId.ximalaya
            ? _SearchKind.playlists
            : _SearchKind.songs;
        _dualSearchTab = _DualSearchTab.all;
        _displayedQuery = null;
        _searchResult = const SearchResultBundle();
        _dualXmSearchResult = const SearchResultBundle();
        _suggestions = const SearchSuggestBundle();
        _searchFilter = const XimalayaSearchFilter();
      }
    });
    if (q.isEmpty) return;
    if (platform == MusicPlatformId.ximalaya || widget.dualSearch) {
      if (immediately) {
        unawaited(
          _resolveSuggestions(
            q,
            sToken,
            widget.dualSearch ? MusicPlatformId.ximalaya : platform,
          ),
        );
      } else {
        _suggestDebounce = Timer(
          const Duration(milliseconds: 120),
          () => _resolveSuggestions(
            q,
            sToken,
            widget.dualSearch ? MusicPlatformId.ximalaya : platform,
          ),
        );
      }
    }
    if (immediately) {
      unawaited(_resolveSearch(q, token, platform));
    } else {
      _debounce = Timer(
        const Duration(milliseconds: 280),
        () => _resolveSearch(q, token, platform),
      );
    }
  }

  void _updateSearchFilter(XimalayaSearchFilter next) {
    if (next == _searchFilter) return;
    final platform = ref.read(browsePlatformProvider);
    setState(() {
      _searchFilter = next;
      _isSearching = _activeQuery.isNotEmpty;
      _searchPage = 1;
      _searchLoadingMore = false;
    });
    if (_activeQuery.isNotEmpty) {
      unawaited(_resolveSearch(_activeQuery, ++_queryToken, platform));
    }
  }

  Future<void> _resolveSuggestions(
    String q,
    int token,
    MusicPlatformId platform,
  ) async {
    try {
      final res = await ref
          .read(musicProviderByIdProvider(platform))
          .fetchSearchSuggestions(q);
      if (!mounted || token != _suggestToken) return;
      setState(() => _suggestions = res);
    } catch (_) {}
  }

  Future<void> _resolveSearch(
    String q,
    int token,
    MusicPlatformId platform, {
    bool append = false,
  }) async {
    final targetPage = append ? (_searchPage + 1) : 1;
    final offset = (targetPage - 1) * _searchPageSize;
    if (append) {
      if (_searchLoadingMore || !_searchHasMore) return;
      setState(() => _searchLoadingMore = true);
    }
    try {
      if (widget.dualSearch && !append) {
        final neProvider = ref.read(
          musicProviderByIdProvider(MusicPlatformId.netease),
        );
        final xmProvider = ref.read(
          musicProviderByIdProvider(MusicPlatformId.ximalaya),
        );
        final both = await Future.wait<SearchResultBundle>([
          neProvider
              .search(q, limit: 24, offset: 0)
              .catchError((_) => const SearchResultBundle()),
          (xmProvider is XimalayaClient
                  ? xmProvider.searchAdvanced(
                      q,
                      limit: 24,
                      offset: 0,
                      filter: _searchFilter,
                    )
                  : xmProvider.search(q, limit: 24, offset: 0))
              .catchError((_) => const SearchResultBundle()),
        ]);
        if (!mounted || token != _queryToken) return;
        setState(() {
          _displayedQuery = q;
          _displayedSearchFilter = _searchFilter;
          _searchResult = both[0];
          _dualXmSearchResult = both[1];
          _searchPage = 1;
          _searchHasMore = false;
          _isSearching = false;
          _searchLoadingMore = false;
        });
        return;
      }

      final provider = ref.read(musicProviderByIdProvider(platform));
      final SearchResultBundle result;
      if (provider is XimalayaClient) {
        result = await provider.searchAdvanced(
          q,
          limit: _searchPageSize,
          offset: offset,
          filter: _searchFilter,
        );
      } else {
        result = await provider.search(
          q,
          limit: _searchPageSize,
          offset: offset,
        );
      }
      if (!mounted || token != _queryToken) return;
      if (append) {
        final seenAlbums = {for (final a in _searchResult.playlists) a.id};
        final seenTracks = {for (final t in _searchResult.tracks) t.id};
        final seenAnchors = {for (final u in _searchResult.anchors) u.uid};
        final mergedPlaylists = <PlaylistSummary>[
          ..._searchResult.playlists,
          for (final a in result.playlists)
            if (seenAlbums.add(a.id)) a,
        ];
        final mergedTracks = <Track>[
          ..._searchResult.tracks,
          for (final t in result.tracks)
            if (seenTracks.add(t.id)) t,
        ];
        final mergedAnchors = <AnchorSummary>[
          ..._searchResult.anchors,
          for (final u in result.anchors)
            if (seenAnchors.add(u.uid)) u,
        ];
        setState(() {
          _searchResult = SearchResultBundle(
            playlists: mergedPlaylists,
            tracks: mergedTracks,
            albums: _searchResult.albums,
            anchors: mergedAnchors,
          );
          _searchPage = targetPage;
          _searchHasMore =
              result.playlists.length >= 12 || result.tracks.length >= 12;
          _searchLoadingMore = false;
        });
      } else {
        setState(() {
          _displayedQuery = q;
          _displayedSearchFilter = _searchFilter;
          _searchResult = result;
          _searchPage = 1;
          _searchHasMore =
              platform == MusicPlatformId.ximalaya &&
              (result.playlists.length >= 12 || result.tracks.length >= 12);
          _isSearching = false;
          _searchLoadingMore = false;
        });
      }
    } catch (e) {
      if (!mounted || token != _queryToken) return;
      setState(() {
        if (!append) {
          _searchError = e.toString();
          _isSearching = false;
        }
        _searchLoadingMore = false;
      });
    }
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
      } else if (platform == MusicPlatformId.ximalaya) {
        await Future.wait<void>([
          ref
              .refresh(hotKeywordsByCategoryProvider((platform, category)).future)
              .then((_) {}),
          _loadXimalayaBrowsePage(reset: true),
        ]);
      } else {
        await Future.wait<Object>([
          ref.refresh(hotKeywordsByCategoryProvider((platform, category)).future),
          ref.refresh(
            exploreCategoryPlaylistsProvider((platform, category, 1)).future,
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
    if (_isExploreRoot) {
      ref.listen(exploreNavigationIntentProvider, (_, next) {
        if (next != null) {
          _consumeNavigationIntent(next);
        }
      });
    }
    final categories = _categoriesFor(platform);
    final activeCategory = categories.contains(_selectedCategory)
        ? _selectedCategory
        : categories.first;
    final refresh = IconButtonData(
      glyph: AppGlyphs.refresh,
      tooltip: '刷新',
      onPressed: _refresh,
    );
    final hPad = context.listInsets.margin;
    final hot = _isExploreRoot
        ? ref.watch(hotKeywordsByCategoryProvider((platform, activeCategory)))
        : null;
    return Scaffold(
      title: _activeQuery.isEmpty ? widget.title : '“$_activeQuery”',
      titleWidget: widget.hasSources ? SourceTitle(widget.title) : null,
      isLoading:
          _isSearching ||
          _searchLoadingMore ||
          _xmLoadingMore ||
          _refreshing ||
          widget.isLoading,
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
            retainDuringTransition: (_, entering) => !entering,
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
                  : (widget.dualSearch
                        ? _buildDualSearchResults(
                            innerContext,
                            topPad: top,
                            bottomPad: bottom,
                            hPad: hPad,
                          )
                        : _buildSearchResults(
                            innerContext,
                            platform: platform,
                            topPad: top,
                            bottomPad: bottom,
                            hPad: hPad,
                          )),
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
    final isSpoken = platform == MusicPlatformId.ximalaya;
    final effectiveSort = isSpoken ? _selectedSort : 1;
    final neteasePlaylists = isSpoken
        ? null
        : ref.watch(
            exploreCategoryPlaylistsProvider((
              platform,
              activeCategory,
              effectiveSort,
            )),
          );
    final xmMetaAsync = isSpoken && activeCategory != '全部'
        ? ref.watch(
            ximalayaCategoryMetadataProvider((
              activeCategory,
              _selectedSubcategory,
            )),
          )
        : null;
    final xmMeta = xmMetaAsync?.value;
    final colorScheme = context.colorScheme;
    final hasActiveFilters =
        _selectedSubcategory.isNotEmpty ||
        _selectedMeta.isNotEmpty ||
        _selectedSort != 1;

    return CustomScrollView(
      key: const ValueKey('explore_browse'),
      controller: _browseScroll,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        // Hot search keyword optical pills (category-scoped on Ximalaya!)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 16),
          sliver: SliverToBoxAdapter(
            child: SpringSwap(
              child: hotKeywords.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (words) => Column(
                  key: ValueKey(('hot', platform, activeCategory)),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Text(
                      isSpoken && activeCategory != '全部'
                          ? '$activeCategory 热门搜索'
                          : '热门搜索',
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

        // 1st-level category pills strip with spring highlight & auto-centering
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
                return SpringChoicePill(
                  key: ValueKey('cat-$cat'),
                  label: cat,
                  selected: cat == activeCategory,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 8,
                  ),
                  onPressed: () => _selectCategory(cat),
                );
              },
            ),
          ),
        ),

        // Ximalaya Book-Finder: 2nd-level subcategories + multi-dimensional filters
        if (isSpoken)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  // Dynamic 2nd-level subcategories & metadata filter panel
                  SpringReveal(
                    visible:
                        activeCategory != '全部' &&
                        xmMeta != null &&
                        (xmMeta.subcategories.isNotEmpty ||
                            xmMeta.filterGroups.isNotEmpty),
                    axis: Axis.vertical,
                    child: xmMeta == null
                        ? const SizedBox.shrink()
                        : _BookFinderFilterPanel(
                            meta: xmMeta,
                            selectedSubcategory: _selectedSubcategory,
                            selectedMeta: _selectedMeta,
                            onSelectSubcategory: _selectSubcategory,
                            onToggleMeta: _toggleMetaOption,
                          ),
                  ),

                  // Sort row + live matched book count + reset button
                  Row(
                    children: [
                      Text(
                        '排序',
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(width: 10),
                      for (final (sortId, sortLabel)
                          in XimalayaClient.categorySorts)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SpringChoicePill(
                            key: ValueKey('xm-sort-$sortId'),
                            label: sortLabel,
                            compact: true,
                            autoCenter: false,
                            selected: _selectedSort == sortId,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            onPressed: () => _selectSort(sortId),
                          ),
                        ),
                      const Spacer(),
                      SpringReveal(
                        visible: _xmTotalCount > 0 && !_xmLoadingFirst,
                        axis: Axis.horizontal,
                        child: ChangingText(
                          '共 ${formatCompactCount(_xmTotalCount)} 部',
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                      SpringReveal(
                        visible: hasActiveFilters && activeCategory != '全部',
                        axis: Axis.horizontal,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TonalButton(
                            key: const ValueKey('xm-filter-reset'),
                            size: TonalButtonSize.compact,
                            label: '重置',
                            onPressed: _resetBookFilters,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        // Category Playlists / Albums Responsive Grid
        if (isSpoken) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 12),
            sliver: SliverToBoxAdapter(
              child: SpringSwap(
                fadeThrough: true,
                child: _xmLoadingFirst && _xmAlbums.isEmpty
                    ? const Padding(
                        key: ValueKey('xm-browse-loading'),
                        padding: EdgeInsets.only(top: 42),
                        child: Center(child: ActivityIndicator.page()),
                      )
                    : _xmBrowseError != null && _xmAlbums.isEmpty
                    ? Center(
                        key: const ValueKey('xm-browse-error'),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 10,
                          children: [
                            Text('加载分类专辑失败：$_xmBrowseError'),
                            TonalButton(
                              label: '重试',
                              glyph: AppGlyphs.refresh,
                              onPressed: () =>
                                  _loadXimalayaBrowsePage(reset: true),
                            ),
                          ],
                        ),
                      )
                    : _xmAlbums.isEmpty
                    ? Padding(
                        key: const ValueKey('xm-browse-empty'),
                        padding: const EdgeInsets.symmetric(vertical: 42),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 10,
                            children: [
                              Text(
                                '当前筛选条件下暂无符合的作品',
                                style: AppTextStyle.subheadline.of(context),
                              ),
                              if (hasActiveFilters)
                                TonalButton(
                                  size: TonalButtonSize.compact,
                                  label: '重置筛选条件',
                                  onPressed: _resetBookFilters,
                                ),
                            ],
                          ),
                        ),
                      )
                    : PlaylistGrid(
                        key: ValueKey((platform, _xmDisplayedKey)),
                        items: _xmAlbums,
                      ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
            sliver: SliverToBoxAdapter(
              child: SpringReveal(
                visible: _xmHasMore && _xmAlbums.isNotEmpty,
                axis: Axis.vertical,
                child: Center(
                  child: _xmLoadingMore
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: ActivityIndicator(),
                        )
                      : TonalButton(
                          key: const ValueKey('xm-browse-load-more'),
                          size: TonalButtonSize.compact,
                          label: _xmTotalCount > _xmAlbums.length
                              ? '加载更多作品（已显示 ${_xmAlbums.length} / ${formatCompactCount(_xmTotalCount)} 部）'
                              : '加载更多作品',
                          onPressed: () =>
                              _loadXimalayaBrowsePage(reset: false),
                        ),
                ),
              ),
            ),
          ),
        ] else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, bottomPad),
            sliver: SliverToBoxAdapter(
              child: SpringSwap(
                fadeThrough: true,
                child: neteasePlaylists!.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.only(top: 42),
                    child: Center(child: ActivityIndicator.page()),
                  ),
                  error: (e, _) => Center(child: Text('加载分类歌单失败：$e')),
                  data: (playlists) => PlaylistGrid(
                    key: ValueKey((platform, activeCategory, effectiveSort)),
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

    final effectiveKind = isSpoken
        ? (_searchKind == _SearchKind.albums
              ? _SearchKind.playlists
              : _searchKind)
        : (_searchKind == _SearchKind.anchors
              ? _SearchKind.songs
              : _searchKind);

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
            (
              _SearchKind.anchors,
              cramped ? '主播' : '主播 (${result.anchors.length})',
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
        ? switch (effectiveKind) {
            _SearchKind.songs => 1,
            _SearchKind.anchors => 2,
            _ => 0,
          }
        : effectiveKind.index;

    Widget buildLoadMoreFooter() {
      if (!isSpoken || !_searchHasMore) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Center(
          child: _searchLoadingMore
              ? const ActivityIndicator()
              : TonalButton(
                  key: const ValueKey('xm-search-load-more'),
                  size: TonalButtonSize.compact,
                  label: '加载更多搜索结果',
                  onPressed: () => _resolveSearch(
                    _activeQuery,
                    _queryToken,
                    platform,
                    append: true,
                  ),
                ),
        ),
      );
    }

    Widget buildTrackList() => CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            4,
            hPad,
            (isSpoken && _searchHasMore) ? 8 : bottomPad,
          ),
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
                                [
                                  t.artistNames,
                                  t.album.name,
                                  if (t.playCount >= 1000)
                                    '${formatCompactCount(t.playCount)}播放',
                                ].join(' · '),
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
        if (isSpoken && _searchHasMore && result.tracks.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
            sliver: SliverToBoxAdapter(child: buildLoadMoreFooter()),
          ),
      ],
    );

    Widget buildPlaylistGrid() => SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
      child: Column(
        children: [
          if (result.playlists.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Text(
                isSpoken && !_searchFilter.isDefault
                    ? '当前筛选条件下未找到匹配专辑'
                    : '未找到相关${isSpoken ? "专辑" : "歌单"}',
                style: AppTextStyle.subheadline.of(context),
              ),
            )
          else
            PlaylistGrid(items: result.playlists),
          if (result.playlists.isNotEmpty) buildLoadMoreFooter(),
        ],
      ),
    );

    Widget buildAnchorList() {
      if (result.anchors.isEmpty) {
        return const Center(child: Text('未找到相关主播'));
      }
      return CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 6, hPad, bottomPad),
            sliver: SuperSliverList(
              extentEstimation: (index, _) => 68.0,
              delegate: SliverChildBuilderDelegate((context, index) {
                final anchor = result.anchors[index];
                final avatar = anchor.resizedAvatar(256);
                return PressSurface(
                  fill: Colors.transparent,
                  shape: AppShape.all(FlowRadius.row),
                  onPressed: () => AnchorDetailPage.open(context, anchor),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: FlowGeometry.rowInset,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        ClipOval(
                          child: (avatar != null && avatar.isNotEmpty)
                              ? MusicArtwork.network(
                                  avatar,
                                  width: 48,
                                  height: 48,
                                )
                              : Container(
                                  width: 48,
                                  height: 48,
                                  color: colorScheme.primary.withValues(
                                    alpha: 0.16,
                                  ),
                                  child: Center(
                                    child: GlyphIcon(
                                      MusicGlyphs.user,
                                      size: 22,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      anchor.nickname,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyle.subheadline.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                  ),
                                  if (anchor.isVerified ||
                                      anchor.anchorGrade > 0)
                                    Container(
                                      margin: const EdgeInsets.only(left: 6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: ShapeDecoration(
                                        color: colorScheme.primary.withValues(
                                          alpha: 0.14,
                                        ),
                                        shape: AppShape.full,
                                      ),
                                      child: Text(
                                        anchor.anchorGrade > 0
                                            ? 'LV.${anchor.anchorGrade}'
                                            : '认证',
                                        style: AppTextStyle.caption2
                                            .of(context, emphasized: true)
                                            .copyWith(
                                              color: colorScheme.primary,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  anchor.statsLine,
                                  if (anchor.description != null &&
                                      anchor.description!.isNotEmpty)
                                    anchor.description!,
                                ].join(' · '),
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
                        GlyphIcon(
                          AppGlyphs.chevronForward,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                );
              }, childCount: result.anchors.length),
            ),
          ),
        ],
      );
    }

    final suggestWords = [
      for (final w in _suggestions.keywords)
        if (w.toLowerCase() != _activeQuery.toLowerCase()) w,
    ];
    final showSuggestStrip =
        isSpoken &&
        (_suggestions.albums.isNotEmpty || suggestWords.isNotEmpty);

    return Column(
      key: const ValueKey('explore_search'),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 8),
          child: Row(
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: ChoiceBar<_SearchKind>(
                    segments: segments,
                    value: effectiveKind,
                    onChanged: (k) => setState(() => _searchKind = k),
                  ),
                ),
              ),
              const Spacer(),
              const SizedBox(width: 10),
              TonalButton(
                size: TonalButtonSize.compact,
                label: _isExploreRoot ? '返回分类' : '返回',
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
        // Book-finder advanced search filter strip (Ximalaya only)
        if (isSpoken)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 6),
              children: [
                for (final (cond, label) in XimalayaClient.searchConditions)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: SpringChoicePill(
                      key: ValueKey('xm-search-cond-$cond'),
                      label: label,
                      compact: true,
                      autoCenter: false,
                      selected: _searchFilter.condition == cond,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 4,
                      ),
                      onPressed: () => _updateSearchFilter(
                        _searchFilter.copyWith(condition: cond),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SpringChoicePill(
                    key: const ValueKey('xm-search-free'),
                    label: '仅看免费',
                    compact: true,
                    autoCenter: false,
                    selected: _searchFilter.freeOnly,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4,
                    ),
                    onPressed: () => _updateSearchFilter(
                      _searchFilter.copyWith(freeOnly: !_searchFilter.freeOnly),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SpringChoicePill(
                    key: const ValueKey('xm-search-finished'),
                    label: '仅看已完结',
                    compact: true,
                    autoCenter: false,
                    selected: _searchFilter.finishedOnly,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4,
                    ),
                    onPressed: () => _updateSearchFilter(
                      _searchFilter.copyWith(
                        finishedOnly: !_searchFilter.finishedOnly,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        SpringReveal(
          visible: showSuggestStrip,
          axis: Axis.vertical,
          child: SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 6),
              children: [
                for (final direct in _suggestions.albums.take(2))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ZoomCollectionTrigger(
                      radius: FlowRadius.thumbnail,
                      detailBuilder: (_) => CollectionDetailPage(
                        initialTitle: direct.name,
                        initialSubtitle: direct.subtitle,
                        initialCoverUrl: direct.coverUrl,
                        albumId: direct.id,
                        platform: MusicPlatformId.ximalaya,
                      ),
                      cardBuilder: (context, open) => PressSurface(
                        fill: colorScheme.primary.withValues(alpha: 0.12),
                        shape: AppShape.full,
                        onPressed: open,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ArtworkHero(
                                child: ClipOval(
                                  child: direct.resizedCover(256) != null
                                      ? MusicArtwork.network(
                                          direct.resizedCover(256)!,
                                          width: 22,
                                          height: 22,
                                        )
                                      : ColoredBox(
                                          color: colorScheme.primary,
                                          child: const SizedBox.square(
                                            dimension: 22,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 180,
                                ),
                                child: Text(
                                  '直达 · ${direct.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyle.caption2
                                      .of(context, emphasized: true)
                                      .copyWith(color: colorScheme.primary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                for (final word in suggestWords.take(8))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: PressSurface(
                      fill: SurfaceLevel.card.colorOf(colorScheme),
                      shape: AppShape.full,
                      onPressed: () =>
                          _onSearchQueryChanged(word, immediately: true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 4,
                        ),
                        child: Center(
                          child: Text(
                            word,
                            style: AppTextStyle.caption2.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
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
                    key: ValueKey((
                      platform,
                      _displayedQuery,
                      _displayedSearchFilter,
                    )),
                    index: stageIndex,
                    itemCount: 3,
                    axis: Axis.horizontal,
                    retainDuringTransition: (_, entering) => !entering,
                    pageBuilder: (context, idx, _) {
                      if (isSpoken) {
                        return switch (idx) {
                          0 => buildPlaylistGrid(),
                          1 => buildTrackList(),
                          _ => buildAnchorList(),
                        };
                      }
                      return switch (_SearchKind.values[idx]) {
                        _SearchKind.songs => buildTrackList(),
                        _SearchKind.playlists => buildPlaylistGrid(),
                        _SearchKind.albums || _SearchKind.anchors =>
                          ListView.builder(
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
                                                        .withValues(
                                                          alpha: 0.16,
                                                        ),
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

  Widget _buildDualSearchResults(
    BuildContext context, {
    required double topPad,
    required double bottomPad,
    required double hPad,
  }) {
    final ne = _searchResult;
    final xm = _dualXmSearchResult;
    final playback = ref.watch(libraryPresentationProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final cs = context.colorScheme;
    final cramped =
        MediaQuery.sizeOf(context).width < 395 ||
        MediaQuery.textScalerOf(context).scale(16) > 18;
    final neCount = ne.tracks.length + ne.playlists.length;
    final xmCount = xm.playlists.length + xm.tracks.length;

    final segments = <(_DualSearchTab, String)>[
      (_DualSearchTab.all, '综合'),
      (
        _DualSearchTab.netease,
        cramped ? '网易云' : '网易云 ($neCount)',
      ),
      (
        _DualSearchTab.ximalaya,
        cramped ? '喜马拉雅' : '喜马拉雅 ($xmCount)',
      ),
    ];

    Widget buildTrackRow(Track t, List<Track> queue, int index) {
      final isCurrent = playback.currentTrack == t;
      final isSpoken = t.platform == MusicPlatformId.ximalaya;
      return TrackMenu(
        track: t,
        child: PressSurface(
          fill: isCurrent ? cs.primary.withValues(alpha: 0.10) : Colors.transparent,
          shape: AppShape.all(FlowRadius.row),
          onPressed: () => isSpoken
              ? controller.resumeSpokenEpisode(t)
              : controller.selectTrack(queue, index),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FlowGeometry.rowInset,
              vertical: 7,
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
                            .copyWith(color: isCurrent ? cs.primary : null),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          isSpoken ? '喜马拉雅' : '网易云',
                          t.artistNames,
                          if (t.album.name.isNotEmpty) t.album.name,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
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
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget buildAllPane() => CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (ne.tracks.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 6),
            sliver: SliverToBoxAdapter(
              child: Text(
                '网易云单曲',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            sliver: SliverList.builder(
              itemCount: ne.tracks.take(6).length,
              itemBuilder: (_, i) => buildTrackRow(ne.tracks[i], ne.tracks, i),
            ),
          ),
        ],
        if (xm.playlists.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                '喜马拉雅有声专辑',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: PlaylistShelf(
              items: xm.playlists.take(10).toList(growable: false),
              inset: hPad,
            ),
          ),
        ],
        if (xm.tracks.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 6),
            sliver: SliverToBoxAdapter(
              child: Text(
                '喜马拉雅单集声音',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            sliver: SliverList.builder(
              itemCount: xm.tracks.take(5).length,
              itemBuilder: (_, i) => buildTrackRow(xm.tracks[i], xm.tracks, i),
            ),
          ),
        ],
        if (ne.playlists.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                '网易云歌单',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: PlaylistShelf(
              items: ne.playlists.take(10).toList(growable: false),
              inset: hPad,
            ),
          ),
        ],
        if (ne.tracks.isEmpty &&
            ne.playlists.isEmpty &&
            xm.playlists.isEmpty &&
            xm.tracks.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Text('未找到相关音乐或有声书')),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );

    Widget buildNeteaseOnlyPane() => CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (ne.tracks.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 12),
            sliver: SuperSliverList(
              extentEstimation: (index, _) => 58.0,
              delegate: SliverChildBuilderDelegate(
                (_, i) => buildTrackRow(ne.tracks[i], ne.tracks, i),
                childCount: ne.tracks.length,
              ),
            ),
          ),
        if (ne.playlists.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                '相关歌单 (${ne.playlists.length})',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
            sliver: SliverToBoxAdapter(
              child: PlaylistGrid(items: ne.playlists),
            ),
          ),
        ] else
          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );

    Widget buildXimalayaOnlyPane() => CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (xm.playlists.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                '有声专辑 (${xm.playlists.length})',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 14),
            sliver: SliverToBoxAdapter(
              child: PlaylistGrid(items: xm.playlists),
            ),
          ),
        ],
        if (xm.tracks.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 6),
            sliver: SliverToBoxAdapter(
              child: Text(
                '单集声音 (${xm.tracks.length})',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
            sliver: SuperSliverList(
              extentEstimation: (index, _) => 58.0,
              delegate: SliverChildBuilderDelegate(
                (_, i) => buildTrackRow(xm.tracks[i], xm.tracks, i),
                childCount: xm.tracks.length,
              ),
            ),
          ),
        ] else
          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );

    return Column(
      key: const ValueKey('explore_search'),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 10, hPad, 8),
          child: Row(
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: ChoiceBar<_DualSearchTab>(
                    segments: segments,
                    value: _dualSearchTab,
                    onChanged: (next) => setState(() => _dualSearchTab = next),
                  ),
                ),
              ),
              const Spacer(),
              const SizedBox(width: 10),
              TonalButton(
                size: TonalButtonSize.compact,
                label: '返回',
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
                    key: ValueKey(('dual', _displayedQuery)),
                    index: _dualSearchTab.index,
                    itemCount: 3,
                    axis: Axis.horizontal,
                    retainDuringTransition: (_, entering) => !entering,
                    pageBuilder: (context, idx, _) => switch (idx) {
                      0 => buildAllPane(),
                      1 => buildNeteaseOnlyPane(),
                      _ => buildXimalayaOnlyPane(),
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _EmbeddedDiscoveryBrowse extends ConsumerStatefulWidget {
  const _EmbeddedDiscoveryBrowse({
    required this.topPad,
    required this.bottomPad,
    this.onTriggerSearch,
  });

  final double topPad;
  final double bottomPad;
  final ValueChanged<String>? onTriggerSearch;

  @override
  ConsumerState<_EmbeddedDiscoveryBrowse> createState() =>
      _EmbeddedDiscoveryBrowseState();
}

class _EmbeddedDiscoveryBrowseState
    extends ConsumerState<_EmbeddedDiscoveryBrowse> {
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
  static const int _xmPageSize = 24;

  final _browseScroll = ScrollController();
  String _selectedCategory = '全部';
  String _selectedSubcategory = '';
  final Map<int, int> _selectedMeta = {};
  int _selectedSort = 1;

  List<PlaylistSummary> _xmAlbums = const [];
  Object _xmDisplayedKey = 'init';
  int _xmTotalCount = 0;
  int _xmPage = 1;
  bool _xmHasMore = false;
  bool _xmLoadingFirst = false;
  bool _xmLoadingMore = false;
  String? _xmBrowseError;
  int _xmBrowseToken = 0;
  int _lastIntentNonce = 0;

  List<String> _categoriesFor(MusicPlatformId platform) =>
      platform == MusicPlatformId.ximalaya
      ? XimalayaClient.exploreCategories
      : _neteaseCategories;

  String get _metaSignature {
    if (_selectedMeta.isEmpty) return '';
    final keys = _selectedMeta.keys.toList()..sort();
    return [for (final k in keys) '${k}_${_selectedMeta[k]}'].join('-');
  }

  @override
  void initState() {
    super.initState();
    _browseScroll.addListener(_onBrowseScroll);
    if (ref.read(browsePlatformProvider) == MusicPlatformId.ximalaya) {
      unawaited(_loadXimalayaBrowsePage(reset: true));
    }
    final pending = ref.read(exploreNavigationIntentProvider);
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _consumeNavigationIntent(pending);
      });
    }
  }

  @override
  void dispose() {
    _browseScroll.removeListener(_onBrowseScroll);
    _browseScroll.dispose();
    super.dispose();
  }

  void _onBrowseScroll() {
    if (ref.read(browsePlatformProvider) != MusicPlatformId.ximalaya) return;
    if (_xmLoadingFirst || _xmLoadingMore || !_xmHasMore) return;
    if (!_browseScroll.hasClients) return;
    final pos = _browseScroll.position;
    if (pos.hasContentDimensions &&
        pos.maxScrollExtent > 0 &&
        pos.pixels >= pos.maxScrollExtent - 340) {
      unawaited(_loadXimalayaBrowsePage(reset: false));
    }
  }

  Future<void> _loadXimalayaBrowsePage({required bool reset}) async {
    final provider = ref.read(
      musicProviderByIdProvider(MusicPlatformId.ximalaya),
    );
    final token = reset ? ++_xmBrowseToken : _xmBrowseToken;
    final targetPage = reset ? 1 : (_xmPage + 1);

    if (reset) {
      setState(() {
        _xmLoadingFirst = true;
        _xmLoadingMore = false;
        _xmBrowseError = null;
        _xmPage = 1;
      });
    } else {
      if (_xmLoadingMore || !_xmHasMore) return;
      setState(() => _xmLoadingMore = true);
    }

    try {
      final XimalayaCategoryPage pageData;
      if (provider is XimalayaClient) {
        pageData = await provider.fetchFilteredCategoryPage(
          category: _selectedCategory,
          subcategoryCode: _selectedSubcategory,
          metaSelections: Map<int, int>.unmodifiable(_selectedMeta),
          sort: _selectedSort,
          page: targetPage,
          pageSize: _xmPageSize,
        );
      } else {
        final list = await provider.fetchSortedCategoryPlaylists(
          category: _selectedCategory,
          limit: _xmPageSize,
          offset: (targetPage - 1) * _xmPageSize,
          sort: _selectedSort,
        );
        pageData = XimalayaCategoryPage(
          albums: list,
          total: list.length,
          page: targetPage,
          pageSize: _xmPageSize,
        );
      }
      if (!mounted || token != _xmBrowseToken) return;
      if (reset) {
        setState(() {
          _xmAlbums = pageData.albums;
          _xmDisplayedKey = (
            _selectedCategory,
            _selectedSubcategory,
            _selectedSort,
            _metaSignature,
            token,
          );
          _xmTotalCount = pageData.total;
          _xmPage = pageData.page;
          _xmHasMore = pageData.hasMore;
          _xmLoadingFirst = false;
          _xmLoadingMore = false;
        });
      } else {
        final seen = {for (final a in _xmAlbums) a.id};
        final merged = <PlaylistSummary>[
          ..._xmAlbums,
          for (final a in pageData.albums)
            if (seen.add(a.id)) a,
        ];
        setState(() {
          _xmAlbums = merged;
          _xmTotalCount = pageData.total > 0 ? pageData.total : merged.length;
          _xmPage = pageData.page;
          _xmHasMore = pageData.hasMore && pageData.albums.isNotEmpty;
          _xmLoadingMore = false;
        });
      }
    } catch (e) {
      if (!mounted || token != _xmBrowseToken) return;
      setState(() {
        if (reset) {
          _xmBrowseError = e.toString();
          _xmLoadingFirst = false;
        }
        _xmLoadingMore = false;
      });
    }
  }

  void _selectCategory(String category) {
    if (_selectedCategory == category &&
        _selectedSubcategory.isEmpty &&
        _selectedMeta.isEmpty) {
      return;
    }
    setState(() {
      _selectedCategory = category;
      _selectedSubcategory = '';
      _selectedMeta.clear();
    });
    if (ref.read(browsePlatformProvider) == MusicPlatformId.ximalaya) {
      unawaited(_loadXimalayaBrowsePage(reset: true));
    }
  }

  void _selectSubcategory(String subCode) {
    if (_selectedSubcategory == subCode) return;
    setState(() {
      _selectedSubcategory = subCode;
      _selectedMeta.removeWhere((gid, _) => gid != 131 && gid != 132);
    });
    unawaited(_loadXimalayaBrowsePage(reset: true));
  }

  void _toggleMetaOption(int groupId, int optionId) {
    setState(() {
      if (_selectedMeta[groupId] == optionId) {
        _selectedMeta.remove(groupId);
      } else {
        _selectedMeta[groupId] = optionId;
      }
    });
    unawaited(_loadXimalayaBrowsePage(reset: true));
  }

  void _resetBookFilters() {
    if (_selectedSubcategory.isEmpty &&
        _selectedMeta.isEmpty &&
        _selectedSort == 1) {
      return;
    }
    setState(() {
      _selectedSubcategory = '';
      _selectedMeta.clear();
      _selectedSort = 1;
    });
    unawaited(_loadXimalayaBrowsePage(reset: true));
  }

  void _selectSort(int sortId) {
    if (_selectedSort == sortId) return;
    setState(() => _selectedSort = sortId);
    if (ref.read(browsePlatformProvider) == MusicPlatformId.ximalaya) {
      unawaited(_loadXimalayaBrowsePage(reset: true));
    }
  }

  void _consumeNavigationIntent(ExploreNavigationIntent intent) {
    if (intent.nonce == _lastIntentNonce) return;
    _lastIntentNonce = intent.nonce;
    final platform = ref.read(browsePlatformProvider);
    if (intent.category case final cat?) {
      final cats = _categoriesFor(platform);
      final target = cats.contains(cat) ? cat : '全部';
      _selectCategory(target);
      if (_browseScroll.hasClients) {
        _browseScroll.jumpTo(0);
      }
    } else if (intent.searchQuery case final q?) {
      widget.onTriggerSearch?.call(q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = ref.watch(browsePlatformProvider);
    ref.listen(exploreNavigationIntentProvider, (_, next) {
      if (next != null) _consumeNavigationIntent(next);
    });
    final categories = _categoriesFor(platform);
    final activeCategory = categories.contains(_selectedCategory)
        ? _selectedCategory
        : categories.first;
    final isSpoken = platform == MusicPlatformId.ximalaya;
    final effectiveSort = isSpoken ? _selectedSort : 1;
    final hotKeywords = ref.watch(
      hotKeywordsByCategoryProvider((platform, activeCategory)),
    );
    final neteasePlaylists = isSpoken
        ? null
        : ref.watch(
            exploreCategoryPlaylistsProvider((
              platform,
              activeCategory,
              effectiveSort,
            )),
          );
    final xmMetaAsync = isSpoken && activeCategory != '全部'
        ? ref.watch(
            ximalayaCategoryMetadataProvider((
              activeCategory,
              _selectedSubcategory,
            )),
          )
        : null;
    final xmMeta = xmMetaAsync?.value;
    final colorScheme = context.colorScheme;
    final hPad = context.listInsets.margin;
    final hasActiveFilters =
        _selectedSubcategory.isNotEmpty ||
        _selectedMeta.isNotEmpty ||
        _selectedSort != 1;

    return CustomScrollView(
      key: const ValueKey('explore_browse'),
      controller: _browseScroll,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, widget.topPad + 8, hPad, 14),
          sliver: SliverToBoxAdapter(
            child: SpringSwap(
              child: hotKeywords.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (words) => Column(
                  key: ValueKey(('hot', platform, activeCategory)),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Text(
                      isSpoken && activeCategory != '全部'
                          ? '$activeCategory 热门搜索'
                          : '热门搜索',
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
                              onPressed: () => widget.onTriggerSearch?.call(w),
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
                return SpringChoicePill(
                  key: ValueKey('cat-$cat'),
                  label: cat,
                  selected: cat == activeCategory,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 8,
                  ),
                  onPressed: () => _selectCategory(cat),
                );
              },
            ),
          ),
        ),
        if (isSpoken)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  SpringReveal(
                    visible:
                        activeCategory != '全部' &&
                        xmMeta != null &&
                        (xmMeta.subcategories.isNotEmpty ||
                            xmMeta.filterGroups.isNotEmpty),
                    axis: Axis.vertical,
                    child: xmMeta == null
                        ? const SizedBox.shrink()
                        : _BookFinderFilterPanel(
                            meta: xmMeta,
                            selectedSubcategory: _selectedSubcategory,
                            selectedMeta: _selectedMeta,
                            onSelectSubcategory: _selectSubcategory,
                            onToggleMeta: _toggleMetaOption,
                          ),
                  ),
                  Row(
                    children: [
                      Text(
                        '排序',
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(width: 10),
                      for (final (sortId, sortLabel)
                          in XimalayaClient.categorySorts)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SpringChoicePill(
                            key: ValueKey('xm-sort-$sortId'),
                            label: sortLabel,
                            compact: true,
                            autoCenter: false,
                            selected: _selectedSort == sortId,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            onPressed: () => _selectSort(sortId),
                          ),
                        ),
                      const Spacer(),
                      SpringReveal(
                        visible: _xmTotalCount > 0 && !_xmLoadingFirst,
                        axis: Axis.horizontal,
                        child: ChangingText(
                          '共 ${formatCompactCount(_xmTotalCount)} 部',
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                      SpringReveal(
                        visible: hasActiveFilters && activeCategory != '全部',
                        axis: Axis.horizontal,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TonalButton(
                            key: const ValueKey('xm-filter-reset'),
                            size: TonalButtonSize.compact,
                            label: '重置',
                            onPressed: _resetBookFilters,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (isSpoken) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 12),
            sliver: SliverToBoxAdapter(
              child: SpringSwap(
                fadeThrough: true,
                child: _xmLoadingFirst && _xmAlbums.isEmpty
                    ? const Padding(
                        key: ValueKey('xm-browse-loading'),
                        padding: EdgeInsets.only(top: 42),
                        child: Center(child: ActivityIndicator.page()),
                      )
                    : _xmBrowseError != null && _xmAlbums.isEmpty
                    ? Center(
                        key: const ValueKey('xm-browse-error'),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 10,
                          children: [
                            Text('加载分类专辑失败：$_xmBrowseError'),
                            TonalButton(
                              label: '重试',
                              glyph: AppGlyphs.refresh,
                              onPressed: () =>
                                  _loadXimalayaBrowsePage(reset: true),
                            ),
                          ],
                        ),
                      )
                    : _xmAlbums.isEmpty
                    ? Padding(
                        key: const ValueKey('xm-browse-empty'),
                        padding: const EdgeInsets.symmetric(vertical: 42),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 10,
                            children: [
                              Text(
                                '当前筛选条件下暂无符合的作品',
                                style: AppTextStyle.subheadline.of(context),
                              ),
                              if (hasActiveFilters)
                                TonalButton(
                                  size: TonalButtonSize.compact,
                                  label: '重置筛选条件',
                                  onPressed: _resetBookFilters,
                                ),
                            ],
                          ),
                        ),
                      )
                    : PlaylistGrid(
                        key: ValueKey((platform, _xmDisplayedKey)),
                        items: _xmAlbums,
                      ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, widget.bottomPad),
            sliver: SliverToBoxAdapter(
              child: SpringReveal(
                visible: _xmHasMore && _xmAlbums.isNotEmpty,
                axis: Axis.vertical,
                child: Center(
                  child: _xmLoadingMore
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: ActivityIndicator(),
                        )
                      : TonalButton(
                          key: const ValueKey('xm-browse-load-more'),
                          size: TonalButtonSize.compact,
                          label: _xmTotalCount > _xmAlbums.length
                              ? '加载更多作品（已显示 ${_xmAlbums.length} / ${formatCompactCount(_xmTotalCount)} 部）'
                              : '加载更多作品',
                          onPressed: () =>
                              _loadXimalayaBrowsePage(reset: false),
                        ),
                ),
              ),
            ),
          ),
        ] else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, widget.bottomPad),
            sliver: SliverToBoxAdapter(
              child: SpringSwap(
                fadeThrough: true,
                child: neteasePlaylists!.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.only(top: 42),
                    child: Center(child: ActivityIndicator.page()),
                  ),
                  error: (e, _) => Center(child: Text('加载分类歌单失败：$e')),
                  data: (playlists) => PlaylistGrid(
                    key: ValueKey((platform, activeCategory, effectiveSort)),
                    items: playlists,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Multi-level subcategory + book-finder facet selector (完本/免费/播讲形式/细分题材).
class _BookFinderFilterPanel extends StatelessWidget {
  const _BookFinderFilterPanel({
    required this.meta,
    required this.selectedSubcategory,
    required this.selectedMeta,
    required this.onSelectSubcategory,
    required this.onToggleMeta,
  });

  final XimalayaCategoryMetadata meta;
  final String selectedSubcategory;
  final Map<int, int> selectedMeta;
  final ValueChanged<String> onSelectSubcategory;
  final void Function(int groupId, int optionId) onToggleMeta;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final rowHeight = 14 + MediaQuery.textScalerOf(context).scale(17);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.card.colorOf(cs).withValues(alpha: 0.72),
        shape: AppShape.all(FlowRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (meta.subcategories.isNotEmpty)
              SizedBox(
                height: rowHeight,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: meta.subcategories.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, idx) {
                    if (idx == 0) {
                      return SpringChoicePill(
                        key: const ValueKey('xm-sub-all'),
                        label: '全部题材',
                        compact: true,
                        selected: selectedSubcategory.isEmpty,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 4,
                        ),
                        onPressed: () => onSelectSubcategory(''),
                      );
                    }
                    final sub = meta.subcategories[idx - 1];
                    return SpringChoicePill(
                      key: ValueKey('xm-sub-${sub.code}'),
                      label: sub.displayName,
                      compact: true,
                      selected: selectedSubcategory == sub.code,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 4,
                      ),
                      onPressed: () => onSelectSubcategory(sub.code),
                    );
                  },
                ),
              ),
            for (final group in meta.filterGroups.take(4))
              SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        group.name,
                        style: AppTextStyle.caption2
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: group.options.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) {
                          final opt = group.options[idx];
                          final active = selectedMeta[group.id] == opt.id;
                          return SpringChoicePill(
                            key: ValueKey('xm-meta-${opt.token}'),
                            label: opt.displayName,
                            compact: true,
                            autoCenter: false,
                            selected: active,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            onPressed: () => onToggleMeta(group.id, opt.id),
                          );
                        },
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
}
