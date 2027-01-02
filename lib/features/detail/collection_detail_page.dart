import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../app/routes.dart';
import '../../app/shell.dart';
import '../../core/library/saved_collections.dart';
import '../../core/models/music_models.dart';
import '../../core/player/listening_progress.dart';
import '../../core/player/player_controller.dart';
import '../../core/providers/ximalaya_client.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/artwork_palette.dart';
import '../../ui/ui.dart';
import '../../widgets/expandable_text_card.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/track_menu.dart';
import '../explore/explore_page.dart';
import '../library/library_page.dart';
import '../platform/platform_hub_pages.dart';
import 'anchor_detail_page.dart';

/// Cover-tinted collection with in-place track search, ascending/descending
/// episode pagination for large spoken albums, and pull-down return.
class CollectionDetailPage extends ConsumerStatefulWidget {
  const CollectionDetailPage({
    super.key,
    required this.initialTitle,
    this.initialSubtitle,
    this.initialDescription,
    this.initialCoverUrl,
    this.playlistId,
    this.albumId,
    this.preloadedDetail,
    this.platform,
  });

  final String initialTitle;
  final String? initialSubtitle;
  final String? initialDescription;
  final String? initialCoverUrl;
  final int? playlistId;
  final int? albumId;
  final CollectionDetailData? preloadedDetail;
  final MusicPlatformId? platform;

  static Future<void> openAlbum(BuildContext context, AlbumRef album) {
    return pushFlowPage<void>(
      context,
      CollectionDetailPage(
        initialTitle: album.name,
        initialCoverUrl: album.coverUrl,
        albumId: album.id,
        platform: album.platform,
      ),
    );
  }

  static Future<void> openPreloaded(
    BuildContext context,
    CollectionDetailData detail,
  ) {
    return pushFlowPage<void>(
      context,
      CollectionDetailPage(
        initialTitle: detail.title,
        initialCoverUrl: detail.coverUrl,
        preloadedDetail: detail,
        platform: detail.platform,
      ),
    );
  }

  @override
  ConsumerState<CollectionDetailPage> createState() =>
      _CollectionDetailPageState();
}

class _CollectionDetailPageState extends ConsumerState<CollectionDetailPage> {
  static const int _xmPageSize = 30;

  CollectionDetailData? _detail;
  List<PlaylistSummary> _similarAlbums = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _ascending = true;
  int _activeRangeStartPage = 1;
  int _nextAppendPage = 2;
  int _request = 0;
  String? _error;
  ArtworkColors _palette = ArtworkColors.fallback;
  String _filterQuery = '';
  bool _animateAppendedRows = false;
  final _revealed = <int>{};
  final _tracks = PullDownController();
  final _information = PullDownController();

  MusicPlatformId get _platform =>
      widget.platform ??
      widget.preloadedDetail?.platform ??
      ref.read(browsePlatformProvider);

  bool get _isXimalayaRemote =>
      _platform == MusicPlatformId.ximalaya && widget.preloadedDetail == null;

  int get _remoteId => widget.albumId ?? widget.playlistId ?? 0;

  @override
  void initState() {
    super.initState();
    _tracks.addListener(_onTracksScroll);
    _loadData();
  }

  @override
  void dispose() {
    _tracks.removeListener(_onTracksScroll);
    _tracks.dispose();
    _information.dispose();
    super.dispose();
  }

  void _onTracksScroll() {
    if (!_isXimalayaRemote ||
        _loading ||
        _loadingMore ||
        _filterQuery.isNotEmpty) {
      return;
    }
    final detail = _detail;
    if (detail == null) return;
    final totalPages = (detail.effectiveTotalCount / _xmPageSize).ceil();
    if (_nextAppendPage > totalPages) return;
    if (!_tracks.hasClients) return;
    final pos = _tracks.position;
    if (pos.hasContentDimensions &&
        pos.pixels >= pos.maxScrollExtent - 320 &&
        pos.maxScrollExtent > 0) {
      unawaited(_appendNextPage());
    }
  }

  // The list endpoint and the detail endpoint may use different CDN hosts.
  // Anchor the entire route, its color and the return flight to the image the
  // user actually pressed. A late metadata response mustn't replace it.
  String? get _sleeve =>
      resizePlatformImage(widget.initialCoverUrl, 512, platform: _platform) ??
      _detail?.resizedCover(512);

  Future<void> _loadData({int startPage = 1, bool? ascending}) async {
    final request = ++_request;
    if (widget.preloadedDetail != null) {
      _detail = widget.preloadedDetail;
      _loading = false;
      _extractPalette(_sleeve);
      return;
    }

    final asc = ascending ?? _ascending;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _animateAppendedRows = false;
      _ascending = asc;
      _activeRangeStartPage = startPage;
      _nextAppendPage = startPage + 1;
      _error = null;
    });

    try {
      final provider = ref.read(musicProviderByIdProvider(_platform));
      final CollectionDetailData loaded;
      if (_platform == MusicPlatformId.ximalaya) {
        loaded = await provider.fetchAlbumPage(
          _remoteId,
          page: startPage,
          pageSize: _xmPageSize,
          ascending: asc,
        );
      } else {
        loaded = widget.albumId != null
            ? await provider.fetchAlbumDetail(widget.albumId!)
            : await provider.fetchPlaylistDetail(widget.playlistId!);
      }
      if (!mounted || request != _request) return;
      for (final t in loaded.tracks) {
        _revealed.add(t.id);
      }
      setState(() {
        _detail = loaded;
        _loading = false;
        _animateAppendedRows = true;
      });
      _extractPalette(_sleeve);
      if (_isXimalayaRemote && startPage == 1 && _similarAlbums.isEmpty) {
        unawaited(_loadSimilarAlbums(loaded, request));
      }
    } catch (e) {
      if (!mounted || request != _request) return;
      if (_detail != null) {
        BannerHost.maybeOf(
          context,
        )?.show('刷新失败，已保留当前曲目', level: BannerLevel.warning);
      }
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _appendNextPage() async {
    final current = _detail;
    if (!_isXimalayaRemote ||
        current == null ||
        _loading ||
        _loadingMore) {
      return;
    }
    final totalPages = (current.effectiveTotalCount / _xmPageSize).ceil();
    if (_nextAppendPage > totalPages) return;

    final request = _request;
    final pageToLoad = _nextAppendPage;
    setState(() => _loadingMore = true);
    try {
      final provider = ref.read(musicProviderByIdProvider(_platform));
      final nextData = await provider.fetchAlbumPage(
        _remoteId,
        page: pageToLoad,
        pageSize: _xmPageSize,
        ascending: _ascending,
      );
      if (!mounted || request != _request) return;
      final seen = current.tracks.toSet();
      final merged = <Track>[
        ...current.tracks,
        for (final t in nextData.tracks)
          if (seen.add(t)) t,
      ];
      setState(() {
        _detail = current.copyWith(
          tracks: List<Track>.unmodifiable(merged),
          totalTrackCount: math.max(
            current.effectiveTotalCount,
            nextData.effectiveTotalCount,
          ),
        );
        _nextAppendPage = pageToLoad + 1;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _loadingMore = false);
      }
    }
  }

  AlbumQueueContinuation? _continuationFor(CollectionDetailData detail) {
    if (!_isXimalayaRemote) return null;
    final totalPages = (detail.effectiveTotalCount / _xmPageSize).ceil();
    if (_nextAppendPage > totalPages) return null;
    return (
      albumId: detail.id,
      totalCount: detail.effectiveTotalCount,
      nextPage: _nextAppendPage,
      pageSize: _xmPageSize,
      ascending: _ascending,
    );
  }

  Future<void> _resumeAlbum(
    CollectionDetailData detail,
    AlbumResumeRecord resume,
    PlayerController controller,
  ) async {
    final existingIdx = detail.tracks.indexWhere((t) => t.id == resume.trackId);
    if (existingIdx >= 0) {
      await controller.playQueue(
        detail.tracks,
        initialIndex: existingIdx,
        initialPosition: Duration(milliseconds: resume.positionMs),
        albumContinuation: _continuationFor(detail),
      );
      return;
    }

    // If the resumed episode lies on another page (via orderNo), jump directly to that page!
    if (resume.orderNo != null &&
        resume.orderNo! > 0 &&
        detail.effectiveTotalCount > 0) {
      final indexZeroBased = _ascending
          ? (resume.orderNo! - 1)
          : (detail.effectiveTotalCount - resume.orderNo!);
      final targetPage =
          (indexZeroBased.clamp(0, detail.effectiveTotalCount - 1) ~/
              _xmPageSize) +
          1;
      await _loadData(startPage: targetPage, ascending: _ascending);
      final refreshed = _detail;
      if (!mounted || refreshed == null) return;
      final idx = refreshed.tracks.indexWhere((t) => t.id == resume.trackId);
      if (idx >= 0) {
        await controller.playQueue(
          refreshed.tracks,
          initialIndex: idx,
          initialPosition: Duration(milliseconds: resume.positionMs),
          albumContinuation: _continuationFor(refreshed),
        );
        return;
      }
    }

    // Fallback: play immediately at the saved offset while hydrating the full
    // album episode queue + pagination continuation in the background.
    await controller.resumeSpokenEpisode(
      Track(
        id: resume.trackId,
        name: resume.trackTitle.isEmpty ? detail.title : resume.trackTitle,
        artists: [ArtistRef(id: 0, name: detail.subtitle.split(' · ').first)],
        album: AlbumRef(
          id: detail.id,
          name: detail.title,
          coverUrl: detail.coverUrl,
          platform: MusicPlatformId.ximalaya,
        ),
        durationMs: resume.durationMs,
        platform: MusicPlatformId.ximalaya,
        orderNo: resume.orderNo,
      ),
      initialPosition: Duration(milliseconds: resume.positionMs),
      albumId: detail.id,
    );
  }

  Future<void> _refreshCollection() async {
    if (_loading) return;
    if (widget.preloadedDetail != null) {
      setState(() => _loading = true);
      try {
        await ref.read(playerControllerProvider.notifier).reloadLocalLibrary();
        if (mounted) BannerHost.maybeOf(context)?.show('已更新本机曲目');
      } catch (_) {
        if (mounted) {
          BannerHost.maybeOf(
            context,
          )?.show('刷新失败，已保留当前曲目', level: BannerLevel.warning);
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      return;
    }
    await _loadData(startPage: _activeRangeStartPage, ascending: _ascending);
  }

  Future<void> _loadSimilarAlbums(
    CollectionDetailData loaded,
    int request,
  ) async {
    try {
      final provider = ref.read(musicProviderByIdProvider(_platform));
      final candidates = await provider.fetchSimilarAlbums(
        loaded.id,
        title: loaded.title,
        tags: loaded.tags,
        limit: 10,
      );
      if (!mounted || request != _request || candidates.isEmpty) return;
      final excluded = {
        loaded.id,
        for (final r in loaded.relatedAlbums) r.id,
      };
      final unique = [
        for (final a in candidates)
          if (excluded.add(a.id)) a,
      ];
      if (unique.isNotEmpty) {
        setState(() => _similarAlbums = unique);
      }
    } catch (_) {}
  }

  Future<void> _openTagInExplore(String tag) async {
    final notifier = ref.read(exploreNavigationIntentProvider.notifier);
    if (XimalayaClient.exploreCategories.contains(tag)) {
      notifier.openCategory(tag);
      ref
          .read(ximalayaHubSectionProvider.notifier)
          .select(XimalayaHubSection.bookFinder);
    } else {
      notifier.openSearch(tag);
    }
    if (ref.read(flowTabProvider) == FlowTab.ximalaya) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      ref.read(flowTabProvider.notifier).select(FlowTab.ximalaya);
    }
  }

  Future<void> _extractPalette(String? coverUrl) async {
    final res = await ArtworkPaletteExtractor.resolve(coverUrl);
    if (!mounted) return;
    setState(() {
      _palette = res.colors;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mobile = ViewScope.isMobileOf(context);
    final platform = _platform;
    final isSpoken = platform == MusicPlatformId.ximalaya;

    final playback = ref.watch(libraryPresentationProvider);
    final progress = isSpoken ? ref.watch(listeningProgressProvider) : null;
    final controller = ref.read(playerControllerProvider.notifier);
    final colorScheme = context.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;

    final local = widget.preloadedDetail;
    final spokenCloudHistory = (local?.id == -12)
        ? (ref.watch(ximalayaCloudHistoryProvider).value ??
              const <XimalayaCloudHistoryEntry>[])
        : const <XimalayaCloudHistoryEntry>[];
    final currentTracks = switch (local?.id) {
      -1 => playback.likedFor(MusicPlatformId.netease),
      -2 => playback.recentFor(MusicPlatformId.netease),
      -11 => playback.likedFor(MusicPlatformId.ximalaya),
      -12 => [
        for (final item in mergeSpokenHistory(
          cloud: spokenCloudHistory,
          localRecent: playback.recentFor(MusicPlatformId.ximalaya),
          progress: progress ?? const ListeningProgressState(),
        ))
          item.track,
      ],
      _ => null,
    };
    final detail = local == null || currentTracks == null
        ? _detail
        : CollectionDetailData(
            id: local.id,
            title: local.title,
            subtitle: local.id == -12 && spokenCloudHistory.isNotEmpty
                ? '云端与本机记录 · ${currentTracks.length} 集'
                : '本机记录 · ${currentTracks.length} ${isSpoken ? "集" : "首"}',
            coverUrl: currentTracks.firstOrNull?.coverUrl ?? local.coverUrl,
            tracks: currentTracks,
            platform: platform,
          );
    final displayDetail =
        detail ??
        CollectionDetailData(
          id: _remoteId,
          title: widget.initialTitle,
          subtitle: widget.initialSubtitle ?? (isSpoken ? '正在加载分集…' : '正在加载曲目…'),
          description: widget.initialDescription,
          coverUrl: widget.initialCoverUrl,
          tracks: const [],
          isAlbum: widget.albumId != null || isSpoken,
          platform: platform,
        );
    final filteredTracks = detail == null
        ? const <Track>[]
        : (_filterQuery.trim().isEmpty
              ? detail.tracks
              : detail.tracks.where((t) {
                  final q = _filterQuery.toLowerCase();
                  return t.name.toLowerCase().contains(q) ||
                      t.artistNames.toLowerCase().contains(q) ||
                      t.album.name.toLowerCase().contains(q);
                }).toList());
    final headerPad = context.listInsets.margin;
    final listPad = headerPad;
    final albumResume = isSpoken && displayDetail.id > 0
        ? progress?.albumOf(displayDetail.id)
        : null;

    return Scaffold(
      title: displayDetail.title,
      isLoading: (_loading && detail != null) || _loadingMore,
      searchInBar: true,
      searchState: AppBarSearchState(
        onSearch: (q) => setState(() => _filterQuery = q),
      ),
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: '刷新',
          onPressed: _refreshCollection,
        ),
      ],
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

          if (_error != null && detail == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Text(
                      '加载失败：$_error',
                      textAlign: TextAlign.center,
                      style: AppTextStyle.subheadline.of(innerContext),
                    ),
                    TonalButton(label: '重试', onPressed: _loadData),
                  ],
                ),
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              // Cover-hue ambient top wash isolated in its own paint layer
              IgnorePointer(
                child: RepaintBoundary(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.45, 1.0],
                        colors: [
                          _palette.primary.withValues(
                            alpha: isDark ? 0.16 : 0.10,
                          ),
                          _palette.secondary.withValues(
                            alpha: isDark ? 0.07 : 0.04,
                          ),
                          SurfaceLevel.page
                              .colorOf(colorScheme)
                              .withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              _CollectionLayout(
                key: const ValueKey('detail_content'),
                mobile: mobile,
                top: topPad,
                bottom: bottomPad,
                inset: headerPad,
                songs: _tracks,
                information: _information,
                header: (width, vertical, artSide) => _buildHeroHeader(
                  innerContext,
                  displayDetail,
                  controller,
                  albumResume: albumResume,
                  mobile: vertical,
                  width: width,
                  artSide: artSide,
                ),
                tracks: _loading && detail == null
                    ? const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 36),
                          child: Center(child: ActivityIndicator()),
                        ),
                      )
                    : _buildTracksSection(
                        innerContext,
                        displayDetail,
                        filteredTracks,
                        playback,
                        progress,
                        controller,
                        listPad: listPad,
                        bottomPad: bottomPad,
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTracksSection(
    BuildContext context,
    CollectionDetailData detail,
    List<Track> tracks,
    PlaybackState playback,
    ListeningProgressState? progress,
    PlayerController controller, {
    required double listPad,
    required double bottomPad,
  }) {
    final total = detail.effectiveTotalCount;
    final totalPages = (total / _xmPageSize).ceil();
    final canLoadMore =
        _isXimalayaRemote &&
        _filterQuery.isEmpty &&
        _nextAppendPage <= totalPages;

    return SliverMainAxisGroup(
      slivers: [
        if (_isXimalayaRemote && total > 0)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(listPad, 0, listPad, 10),
            sliver: SliverToBoxAdapter(
              child: _buildEpisodeControls(context, detail),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            listPad,
            0,
            listPad,
            (canLoadMore ||
                    detail.relatedAlbums.isNotEmpty ||
                    _similarAlbums.isNotEmpty)
                ? 12
                : bottomPad,
          ),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 62.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              final track = tracks[index];
              final prog = progress?.trackOf(track.id);
              final isFreshAppend =
                  _animateAppendedRows && _revealed.add(track.id);
              final row = _DetailTrackRow(
                index: index,
                track: track,
                isCurrent: playback.currentTrack == track,
                isLiked: playback.isLiked(track),
                progress: prog,
                onLike: () => controller.toggleLike(track),
                onPlay: () {
                  if (widget.preloadedDetail?.id == -12 &&
                      track.platform == MusicPlatformId.ximalaya &&
                      track.album.id > 0) {
                    controller.resumeSpokenEpisode(track);
                    return;
                  }
                  final position = identical(tracks, detail.tracks)
                      ? index
                      : detail.tracks.indexOf(track);
                  if (position >= 0) {
                    controller.selectTrack(
                      detail.tracks,
                      position,
                      albumContinuation: _continuationFor(detail),
                    );
                  }
                },
              );
              if (!isFreshAppend) {
                return KeyedSubtree(
                  key: ValueKey((track.platform, track.id, index)),
                  child: row,
                );
              }
              return SpringBuilder(
                key: ValueKey((track.platform, track.id, index)),
                from: 0,
                value: 1,
                spring: Springs.fade,
                builder: (context, opacity, child) {
                  final clamped = opacity.clamp(0.0, 1.0);
                  if (clamped >= 0.999) return child!;
                  return Opacity(opacity: clamped, child: child);
                },
                child: row,
              );
            }, childCount: tracks.length),
          ),
        ),
        if (canLoadMore)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              listPad,
              4,
              listPad,
              (detail.relatedAlbums.isNotEmpty || _similarAlbums.isNotEmpty)
                  ? 18
                  : bottomPad,
            ),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: _loadingMore
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: ActivityIndicator(),
                      )
                    : TonalButton(
                        size: TonalButtonSize.compact,
                        label:
                            '加载更多分集（已显示 ${detail.tracks.length} / $total 集）',
                        onPressed: _appendNextPage,
                      ),
              ),
            ),
          ),
        if (detail.relatedAlbums.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(listPad, 8, listPad, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                '主播其他专辑',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: _similarAlbums.isNotEmpty ? 16 : bottomPad,
            ),
            sliver: SliverToBoxAdapter(
              child: PlaylistShelf(
                items: detail.relatedAlbums,
                inset: listPad,
              ),
            ),
          ),
        ],
        if (_similarAlbums.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(listPad, 8, listPad, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                '相似好书推荐',
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.only(bottom: bottomPad),
            sliver: SliverToBoxAdapter(
              child: PlaylistShelf(
                items: _similarAlbums,
                inset: listPad,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildEpisodeControls(
    BuildContext context,
    CollectionDetailData detail,
  ) {
    final total = detail.effectiveTotalCount;
    // Group range pills by 90 episodes (3 pages of 30) or 30 episodes if <= 240
    final pagesPerRange = total > 300 ? 3 : 1;
    final chunkSize = _xmPageSize * pagesPerRange;
    final chunkCount = (total / chunkSize).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '选集 · 共 $total 集',
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
            ),
            TonalButton(
              key: const ValueKey('xm-episode-sort'),
              size: TonalButtonSize.compact,
              glyph: AppGlyphs.sort,
              label: _ascending ? '正序' : '倒序',
              onPressed: _loading
                  ? null
                  : () => _loadData(startPage: 1, ascending: !_ascending),
            ),
          ],
        ),
        if (chunkCount > 1)
          SizedBox(
            height: 16 + MediaQuery.textScalerOf(context).scale(18),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: chunkCount,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final startPage = idx * pagesPerRange + 1;
                final selected =
                    _activeRangeStartPage >= startPage &&
                    _activeRangeStartPage < startPage + pagesPerRange;
                final String label;
                if (_ascending) {
                  final from = idx * chunkSize + 1;
                  final to = math.min(total, (idx + 1) * chunkSize);
                  label = '$from-$to';
                } else {
                  final from = total - idx * chunkSize;
                  final to = math.max(1, total - (idx + 1) * chunkSize + 1);
                  label = '$from-$to';
                }
                return SpringChoicePill(
                  key: ValueKey('xm-range-$startPage'),
                  label: label,
                  compact: true,
                  selected: selected,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 6,
                  ),
                  onPressed: () =>
                      _loadData(startPage: startPage, ascending: _ascending),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildHeroHeader(
    BuildContext context,
    CollectionDetailData detail,
    PlayerController controller, {
    required AlbumResumeRecord? albumResume,
    required bool mobile,
    required double width,
    double? artSide,
  }) {
    final cover = _sleeve;
    final colorScheme = context.colorScheme;
    final isSpoken = _platform == MusicPlatformId.ximalaya;
    final side =
        artSide ??
        (mobile
            ? (width * .47).clamp(164.0, 222.0)
            : (width * .34).clamp(188.0, 264.0));

    final artwork = ArtworkHero(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: AppShape.all(FlowRadius.album),
          shadows: const [
            BoxShadow(
              color: Color(0x36000000),
              blurRadius: 28,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(FlowRadius.album),
          child: SizedBox(
            width: side,
            height: side,
            child: (cover != null && cover.isNotEmpty)
                ? MusicArtwork.network(cover)
                : ColoredBox(
                    color: _palette.primary,
                    child: const Center(
                      child: GlyphIcon(
                        MusicGlyphs.heartSolid,
                        size: 56,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );

    final remoteId = _remoteId;
    final coverBox = Stack(
      clipBehavior: Clip.none,
      children: [
        artwork,
        if (remoteId > 0 && widget.preloadedDetail == null)
          PositionedDirectional(
            end: 8,
            bottom: 8,
            child: _SaveButton(
              item: SavedCollection(
                id: remoteId,
                kind: (widget.albumId != null || isSpoken)
                    ? CollectionKind.album
                    : CollectionKind.playlist,
                title: detail.title,
                subtitle: _detail?.subtitle ?? widget.initialSubtitle ?? '',
                coverUrl: cover,
                platform: _platform,
              ),
              cloudSubscribed: _detail?.isSubscribed,
              onCloudChanged: (subscribed) {
                if (_detail != null) {
                  setState(() {
                    _detail = _detail!.copyWith(isSubscribed: subscribed);
                  });
                }
              },
            ),
          ),
      ],
    );

    final resumeLabel = albumResume == null
        ? null
        : (albumResume.orderNo != null
              ? '继续播放 · 第${albumResume.orderNo}集 ${albumResume.formattedPosition}'
              : '继续播放 · ${albumResume.formattedPosition}');

    final metaColumn = Column(
      crossAxisAlignment: mobile
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          detail.title,
          textAlign: mobile ? TextAlign.center : TextAlign.start,
          style: AppTextStyle.title1.of(context, emphasized: true),
        ),
        const SizedBox(height: 6),
        Text(
          detail.subtitle,
          textAlign: mobile ? TextAlign.center : TextAlign.start,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        if (detail.anchor != null && detail.anchor!.uid > 0) ...[
          const SizedBox(height: 10),
          LiftedPress(
            child: PressSurface(
              key: const ValueKey('detail-anchor-capsule'),
              fill: SurfaceLevel.card.colorOf(colorScheme),
              shape: AppShape.full,
              onPressed: () => AnchorDetailPage.open(context, detail.anchor!),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(5, 4, 11, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipOval(
                      child: detail.anchor!.resizedAvatar(256) != null
                          ? MusicArtwork.network(
                              detail.anchor!.resizedAvatar(256)!,
                              width: 24,
                              height: 24,
                            )
                          : ColoredBox(
                              color: colorScheme.primary.withValues(
                                alpha: 0.16,
                              ),
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: Center(
                                  child: GlyphIcon(
                                    MusicGlyphs.user,
                                    size: 13,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        detail.anchor!.followersCount > 0
                            ? '${detail.anchor!.nickname} · ${formatCompactCount(detail.anchor!.followersCount)}粉丝'
                            : detail.anchor!.nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    GlyphIcon(
                      AppGlyphs.chevronForward,
                      size: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (detail.tags.isNotEmpty ||
            (detail.updateDate != null && detail.updateDate!.isNotEmpty) ||
            detail.subscribeCount >= 1000) ...[
          const SizedBox(height: 9),
          Wrap(
            alignment: mobile ? WrapAlignment.center : WrapAlignment.start,
            spacing: 6,
            runSpacing: 6,
            children: [
              if (detail.subscribeCount >= 1000)
                _MetaBadgeChip(
                  label: '${formatCompactCount(detail.subscribeCount)}订阅',
                ),
              if (detail.updateDate != null && detail.updateDate!.isNotEmpty)
                _MetaBadgeChip(label: '更新 ${detail.updateDate}'),
              for (final tag in detail.tags.take(5))
                _MetaBadgeChip(
                  label: tag,
                  onTap: isSpoken ? () => _openTagInExplore(tag) : null,
                ),
            ],
          ),
        ],
        if (_fullAlbumIntro(detail) case final fullIntro?
            when fullIntro.isNotEmpty) ...[
          const SizedBox(height: 10),
          ExpandableTextSection(
            key: ValueKey(('album-intro', detail.id)),
            text: fullIntro,
            collapsedMaxLines: 2,
            textAlign: mobile ? TextAlign.center : TextAlign.start,
            expandLabel: '展开完整简介',
            collapseLabel: '收起简介',
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          alignment: mobile ? WrapAlignment.center : WrapAlignment.start,
          spacing: 12,
          runSpacing: 10,
          children: [
            if (albumResume != null) ...[
              LiftedPress(
                child: FilledButton(
                  onPressed: () => _resumeAlbum(detail, albumResume, controller),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      const GlyphIcon(MusicGlyphs.play, size: 17),
                      Flexible(
                        child: Text(
                          resumeLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              LiftedPress(
                child: TonalButton(
                  label: '从头播放',
                  glyph: MusicGlyphs.play,
                  onPressed: detail.tracks.isEmpty
                      ? null
                      : () => controller.playQueue(
                          detail.tracks,
                          initialPosition: Duration.zero,
                          albumContinuation: _continuationFor(detail),
                        ),
                ),
              ),
            ] else ...[
              LiftedPress(
                child: FilledButton(
                  onPressed: detail.tracks.isEmpty
                      ? null
                      : () => controller.playQueue(
                          detail.tracks,
                          albumContinuation: _continuationFor(detail),
                        ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      const GlyphIcon(MusicGlyphs.play, size: 17),
                      Text(isSpoken ? '开始收听' : '播放全部'),
                    ],
                  ),
                ),
              ),
              if (!isSpoken)
                LiftedPress(
                  child: TonalButton(
                    label: '随机播放',
                    glyph: MusicGlyphs.shuffle,
                    onPressed: detail.tracks.isEmpty
                        ? null
                        : () =>
                              controller.playQueue(detail.tracks, shuffle: true),
                  ),
                ),
            ],
          ],
        ),
      ],
    );

    if (mobile) {
      return Column(
        children: [coverBox, const SizedBox(height: 18), metaColumn],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        coverBox,
        const SizedBox(width: 26),
        Expanded(child: metaColumn),
      ],
    );
  }

  static String? _fullAlbumIntro(CollectionDetailData detail) {
    final parts = <String>[
      if (detail.sellingPoint != null &&
          detail.sellingPoint!.isNotEmpty &&
          detail.sellingPoint != detail.description)
        '【推荐语】${detail.sellingPoint!}',
      if (detail.description != null && detail.description!.isNotEmpty)
        detail.description!,
      if (detail.outline != null && detail.outline!.isNotEmpty)
        '【故事大纲】\n${detail.outline!}',
      if (detail.produceTeam != null && detail.produceTeam!.isNotEmpty)
        '【制作团队】${detail.produceTeam!}',
    ];
    if (parts.isEmpty) return null;
    return parts.join('\n\n');
  }
}

class _MetaBadgeChip extends StatelessWidget {
  const _MetaBadgeChip({required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      child: Text(
        label,
        style: AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: cs.primary),
      ),
    );
    if (onTap == null) {
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: cs.primary.withValues(alpha: 0.10),
          shape: AppShape.full,
        ),
        child: body,
      );
    }
    return LiftedPress(
      child: PressSurface(
        key: ValueKey('detail-tag-$label'),
        fill: cs.primary.withValues(alpha: 0.10),
        shape: AppShape.full,
        onPressed: onTap,
        child: body,
      ),
    );
  }
}

/// Keep one song viewport and scroll position across every window size.
/// Only the header moves between an inline sliver and a stationary column.
class _CollectionLayout extends StatelessWidget {
  const _CollectionLayout({
    super.key,
    required this.mobile,
    required this.top,
    required this.bottom,
    required this.inset,
    required this.songs,
    required this.information,
    required this.header,
    required this.tracks,
  });

  final bool mobile;
  final double top, bottom, inset;
  final ScrollController songs, information;
  final Widget Function(double width, bool vertical, double? artSide) header;
  final Widget tracks;
  static const _physics = BouncingScrollPhysics(
    parent: AlwaysScrollableScrollPhysics(),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final paired = w >= 710 && h >= 548 && (w > h * .94 || w > 1050);
      final column = math.min(w * .49, (w * .38).clamp(308.0, 420.0));
      return SpringBuilder(
        value: paired ? 1 : 0,
        spring: Springs.size,
        builder: (context, progress, _) {
          final split = progress.clamp(0.0, 1.0);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (split > 0) _sideColumn(column, h, split),
              Expanded(
                key: const ValueKey('detail_songs'),
                child: CustomScrollView(
                  key: const ValueKey('detail_track_list'),
                  controller: songs,
                  physics: _physics,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.only(top: top + 16),
                        child: split >= 1
                            ? null
                            : _inline(w - column * split, split),
                      ),
                    ),
                    tracks,
                  ],
                ),
              ),
            ],
          );
        },
      );
    },
  );

  Widget _sideColumn(double width, double height, double split) {
    final side = math.min(
      width - 2 * inset,
      (height - top - bottom - 209).clamp(184.0, 308.0),
    );
    return SizedBox(
      key: const ValueKey('detail_side_info'),
      width: width * split,
      child: ClipRect(
        clipBehavior: split == 1 ? Clip.none : Clip.hardEdge,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width,
          maxWidth: width,
          child: _headerLayer(
            opacity: split,
            enabled: split >= .5,
            child: SingleChildScrollView(
              controller: information,
              physics: _physics,
              padding: EdgeInsets.fromLTRB(inset, top + 24, inset, bottom),
              child: header(width, true, side),
            ),
          ),
        ),
      ),
    );
  }

  Widget _inline(double width, double split) => ClipRect(
    clipBehavior: split == 0 ? Clip.none : Clip.hardEdge,
    child: Align(
      heightFactor: 1 - split,
      alignment: Alignment.topCenter,
      child: _headerLayer(
        opacity: 1 - split,
        enabled: split < .5,
        child: Padding(
          padding: EdgeInsets.fromLTRB(inset, 0, inset, 20),
          child: header(width, mobile || width < 530, null),
        ),
      ),
    ),
  );

  Widget _headerLayer({
    required double opacity,
    required bool enabled,
    required Widget child,
  }) => IgnorePointer(
    ignoring: !enabled,
    child: ExcludeSemantics(
      excluding: !enabled,
      child: Fade(
        opacity: opacity,
        child: HeroMode(enabled: enabled, child: child),
      ),
    ),
  );
}

class _DetailTrackRow extends StatelessWidget {
  const _DetailTrackRow({
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.isLiked,
    required this.onPlay,
    required this.onLike,
    this.progress,
  });

  final int index;
  final Track track;
  final bool isCurrent;
  final bool isLiked;
  final VoidCallback onPlay;
  final VoidCallback onLike;
  final TrackProgressRecord? progress;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final displayNumber = track.orderNo ?? (index + 1);
    final badge = track.accessBadge;
    final progressHint = progress == null
        ? (track.breakSecond != null && track.breakSecond! > 0
              ? '已听 ${(track.breakSecond! * 100000 / math.max(1000, track.durationMs)).clamp(1, 99).round()}%'
              : null)
        : (progress!.completed
              ? '已听完'
              : '已听 ${(progress!.ratio * 100).clamp(1, 99).round()}%');

    return TrackMenu(
      track: track,
      child: PressSurface(
        fill: isCurrent
            ? colorScheme.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        shape: AppShape.all(FlowRadius.row),
        onPressed: onPlay,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FlowGeometry.rowInset,
            vertical: 8,
          ),
          child: Row(
            children: [
              SizedBox(
                width: displayNumber >= 1000 ? 36 : 28,
                child: Text(
                  '$displayNumber',
                  textAlign: TextAlign.center,
                  style: AppTextStyle.caption1
                      .of(context, emphasized: isCurrent)
                      .copyWith(
                        color: isCurrent
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                ),
              ),
              const SizedBox(width: 8),
              TrackArtwork(
                track: track,
                current: isCurrent,
                side: FlowGeometry.thumb,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(
                            color: isCurrent ? colorScheme.primary : null,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      progressHint != null
                          ? '$progressHint · ${track.artistNames}'
                          : '${track.artistNames} · ${track.album.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: progress?.completed == true
                                ? colorScheme.primary.withValues(alpha: 0.85)
                                : colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              if (badge != null)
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
                        color: colorScheme.primary.withValues(alpha: 0.5),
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
              LiftedPress(
                child: PressSurface(
                  fill: Colors.transparent,
                  shape: AppShape.circle,
                  onPressed: onLike,
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Center(
                      child: ChangingGlyph(
                        isLiked ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
                        size: 17,
                        color: isLiked
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                track.formattedDuration,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveButton extends ConsumerWidget {
  const _SaveButton({
    required this.item,
    this.cloudSubscribed,
    this.onCloudChanged,
  });
  final SavedCollection item;
  final bool? cloudSubscribed;
  final ValueChanged<bool>? onCloudChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localSaved = ref.watch(
      savedCollectionsProvider.select((s) => s.any((e) => e.key == item.key)),
    );
    final isXimalaya = item.platform == MusicPlatformId.ximalaya;
    final xmLoggedIn = ref.watch(
      appSettingsProvider.select((s) => s.isXimalayaLoggedIn),
    );
    final saved = isXimalaya && xmLoggedIn && cloudSubscribed != null
        ? (localSaved || cloudSubscribed == true)
        : localSaved;
    final label = saved ? '取消收藏${item.kind.label}' : '收藏${item.kind.label}';
    return Semantics(
      label: label,
      button: true,
      toggled: saved,
      child: Tooltip(
        message: label,
        child: ElasticPress(
          child: PressSurface(
            key: const ValueKey('save-collection'),
            fill: const Color(0xA8000000),
            shape: AppShape.circle,
            onPressed: () async {
              final targetSaved = !saved;
              var ok = true;
              if (localSaved != targetSaved) {
                ok = await ref
                    .read(savedCollectionsProvider.notifier)
                    .toggle(item);
              }
              var syncedCloud = false;
              if (isXimalaya && xmLoggedIn) {
                syncedCloud = await ref
                    .read(ximalayaClientProvider)
                    .setAlbumSubscription(item.id, subscribe: targetSaved);
                if (syncedCloud) {
                  onCloudChanged?.call(targetSaved);
                  ref.invalidate(ximalayaSubscribedAlbumsProvider);
                }
              }
              if (!context.mounted) return;
              if (ok || syncedCloud) {
                final toast = targetSaved
                    ? (syncedCloud ? '已收藏并同步到喜马拉雅订阅' : '已收藏到音乐库')
                    : (syncedCloud ? '已取消收藏并同步取消云端订阅' : '已取消收藏');
                BannerHost.maybeOf(context)?.show(toast);
              } else {
                BannerHost.maybeOf(
                  context,
                )?.show('无法保存收藏，请重试', level: BannerLevel.warning);
              }
            },
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: ChangingGlyph(
                  saved ? Glyphs.check : AppGlyphs.star,
                  size: 22,
                  color: const Color(0xffffffff),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
