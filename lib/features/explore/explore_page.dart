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

final hotKeywordsProvider =
    FutureProvider.family<List<String>, MusicPlatformId>((ref, platform) async {
      return ref
          .watch(musicProviderByIdProvider(platform))
          .fetchHotSearchKeywords();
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

enum _SearchKind { songs, playlists, albums, anchors }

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
  int _selectedSort = 1;
  String _activeQuery = '';
  int _queryToken = 0;
  int _suggestToken = 0;
  String? _displayedQuery;
  bool _isSearching = false;
  String? _searchError;
  SearchResultBundle _searchResult = const SearchResultBundle();
  SearchSuggestBundle _suggestions = const SearchSuggestBundle();
  _SearchKind _searchKind = _SearchKind.songs;
  Timer? _debounce;
  Timer? _suggestDebounce;

  List<String> _categoriesFor(MusicPlatformId platform) =>
      platform == MusicPlatformId.ximalaya
      ? XimalayaClient.exploreCategories
      : _neteaseCategories;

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
      if (q.isEmpty) {
        _suggestions = const SearchSuggestBundle();
      }
      if (starting) {
        _searchKind = platform == MusicPlatformId.ximalaya
            ? _SearchKind.playlists
            : _SearchKind.songs;
        _displayedQuery = null;
        _searchResult = const SearchResultBundle();
        _suggestions = const SearchSuggestBundle();
      }
    });
    if (q.isEmpty) return;
    if (platform == MusicPlatformId.ximalaya) {
      if (immediately) {
        unawaited(_resolveSuggestions(q, sToken, platform));
      } else {
        _suggestDebounce = Timer(
          const Duration(milliseconds: 120),
          () => _resolveSuggestions(q, sToken, platform),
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
    _suggestDebounce?.cancel();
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
            exploreCategoryPlaylistsProvider((
              platform,
              category,
              platform == MusicPlatformId.ximalaya ? _selectedSort : 1,
            )).future,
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
    final isSpoken = platform == MusicPlatformId.ximalaya;
    final effectiveSort = isSpoken ? _selectedSort : 1;
    final categoryPlaylists = ref.watch(
      exploreCategoryPlaylistsProvider((
        platform,
        activeCategory,
        effectiveSort,
      )),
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

        // Category pills strip with spring highlight & auto-centering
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
                  onPressed: () => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
        ),

        if (isSpoken)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Text(
                    '排序',
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 10),
                  for (final (sortId, sortLabel)
                      in XimalayaClient.categorySorts) ...[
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
                        onPressed: () =>
                            setState(() => _selectedSort = sortId),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

        // Category Playlists / Albums Responsive Grid (each card uses OpenContainer.zoom!)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 16, hPad, bottomPad),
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
      ],
    );

    Widget buildPlaylistGrid() => SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
      child: PlaylistGrid(items: result.playlists),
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
                    key: ValueKey((platform, _displayedQuery)),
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
