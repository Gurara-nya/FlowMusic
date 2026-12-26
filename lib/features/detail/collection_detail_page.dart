import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../app/routes.dart';
import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/artwork_palette.dart';
import '../../design_system/cover_flow_view.dart';
import '../../ui/ui.dart';

/// Artwork-tinted Playlist / Album / Local-Collection detail page built on
/// PaperBase's optical `Scaffold` (with water-droplet in-bar search morphing,
/// `SuperSliverList` 120fps virtualization, `PressSurface` sparkle rows,
/// and continuous `SpringSwap` into 3D Cover Flow).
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
  });

  final String initialTitle;
  final String? initialSubtitle;
  final String? initialDescription;
  final String? initialCoverUrl;
  final int? playlistId;
  final int? albumId;
  final CollectionDetailData? preloadedDetail;

  static Future<void> openAlbum(BuildContext context, AlbumRef album) {
    return pushFlowPage<void>(
      context,
      CollectionDetailPage(
        initialTitle: album.name,
        initialCoverUrl: album.coverUrl,
        albumId: album.id,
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
      ),
    );
  }

  @override
  ConsumerState<CollectionDetailPage> createState() =>
      _CollectionDetailPageState();
}

class _CollectionDetailPageState extends ConsumerState<CollectionDetailPage> {
  CollectionDetailData? _detail;
  bool _loading = true;
  String? _error;
  ArtworkColors _palette = ArtworkColors.fallback;
  String _filterQuery = '';
  bool? _manualCoverFlowOverride;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (widget.preloadedDetail != null) {
      _detail = widget.preloadedDetail;
      _loading = false;
      _extractPalette(_detail!.coverUrl);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final client = ref.read(neteaseClientProvider);
      final loaded = widget.albumId != null
          ? await client.fetchAlbumDetail(widget.albumId!)
          : await client.fetchPlaylistDetail(widget.playlistId!);
      if (!mounted) return;
      setState(() {
        _detail = loaded;
        _loading = false;
      });
      _extractPalette(loaded.coverUrl ?? widget.initialCoverUrl);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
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
    final size = ViewScope.sizeOf(context);
    final mobile = ViewScope.isMobileOf(context);
    final isMobileLandscape = size.width > size.height && size.height < 520;
    final autoCf = ref.watch(
      appSettingsProvider.select((s) => s.autoLandscapeCoverFlow),
    );
    final showCoverFlow =
        _manualCoverFlowOverride ?? (isMobileLandscape && autoCf);

    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final colorScheme = context.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;

    final detail = _detail;
    final displayDetail =
        detail ??
        CollectionDetailData(
          id: widget.playlistId ?? widget.albumId ?? 0,
          title: widget.initialTitle,
          subtitle: widget.initialSubtitle ?? '正在加载曲目…',
          description: widget.initialDescription,
          coverUrl: widget.initialCoverUrl,
          tracks: const [],
          isAlbum: widget.albumId != null,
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
    final headerPad = ((size.width - 400.0) / 30.0 + 18.0).clamp(18.0, 28.0);
    final listPad = ((size.width - 400.0) / 30.0 + 12.0).clamp(12.0, 22.0);

    return Scaffold(
      title: displayDetail.title,
      isLoading: false,
      searchState: (detail != null && detail.tracks.length > 4 && !showCoverFlow)
          ? AppBarSearchState(
              onSearch: (q) => setState(() => _filterQuery = q),
            )
          : null,
      iconActions: [
        if (detail != null && detail.tracks.isNotEmpty)
          IconButtonData(
            glyph: showCoverFlow ? AppGlyphs.dashboard : MusicGlyphs.coverFlow,
            tooltip: showCoverFlow ? '切换到曲目列表' : '切换到 3D 封面流',
            onPressed: () {
              setState(() => _manualCoverFlowOverride = !showCoverFlow);
            },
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
                    TonalButton(
                      label: '重试',
                      onPressed: _loadData,
                    ),
                  ],
                ),
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              // Cover-hue ambient top wash
              IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 460),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.45, 1.0],
                      colors: [
                        _palette.primary.withValues(
                          alpha: isDark ? 0.36 : 0.22,
                        ),
                        _palette.secondary.withValues(
                          alpha: isDark ? 0.14 : 0.06,
                        ),
                        SurfaceLevel.page.colorOf(colorScheme).withValues(
                          alpha: 0.0,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              SpringSwap(
                resizes: false,
                duration: const Duration(milliseconds: 320),
                child: showCoverFlow && detail != null
                    ? Padding(
                        key: const ValueKey('detail_cover_flow'),
                        padding: EdgeInsets.only(top: topPad),
                        child: CoverFlowView(
                          items: [
                            for (final t in detail.tracks)
                              CoverFlowItemData(
                                id: '${t.id}',
                                title: t.name,
                                subtitle: '${t.artistNames} · ${t.album.name}',
                                coverUrl: t.resizedCover(512),
                              ),
                          ],
                          bottomInset: bottomPad,
                          onOpen: (item) {
                            final idx = detail.tracks.indexWhere(
                              (t) => '${t.id}' == item.id,
                            );
                            if (idx >= 0) {
                              controller.playQueue(
                                detail.tracks,
                                initialIndex: idx,
                              );
                            }
                          },
                          onPlay: (item) {
                            final idx = detail.tracks.indexWhere(
                              (t) => '${t.id}' == item.id,
                            );
                            if (idx >= 0) {
                              controller.playQueue(
                                detail.tracks,
                                initialIndex: idx,
                              );
                            }
                          },
                        ),
                      )
                    : CustomScrollView(
                        key: const ValueKey('detail_track_list'),
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        slivers: [
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              headerPad,
                              topPad + 16,
                              headerPad,
                              20,
                            ),
                            sliver: SliverToBoxAdapter(
                              child: _buildHeroHeader(
                                innerContext,
                                displayDetail,
                                controller,
                                mobile: mobile,
                                width: size.width,
                              ),
                            ),
                          ),
                          if (_loading && detail == null)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 36),
                                child: Center(child: ActivityIndicator()),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                listPad,
                                0,
                                listPad,
                                bottomPad,
                              ),
                              sliver: SuperSliverList(
                                extentEstimation: (index, _) => 62.0,
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final track = filteredTracks[index];
                                    final isCurrent =
                                        playback.currentTrack?.id == track.id;
                                    final liked = playback.isLiked(track);
                                    return SpringBuilder(
                                      from: 0,
                                      value: 1,
                                      spring: Springs.fade,
                                      builder: (context, opacity, child) =>
                                          Opacity(
                                            opacity: opacity.clamp(0.0, 1.0),
                                            child: child,
                                          ),
                                      child: _DetailTrackRow(
                                        index: index,
                                        track: track,
                                        isCurrent: isCurrent,
                                        isLiked: liked,
                                        onLike: () =>
                                            controller.toggleLike(track),
                                        onPlay: () {
                                          if (detail == null) return;
                                          final fullIdx = detail.tracks
                                              .indexWhere(
                                                (t) => t.id == track.id,
                                              );
                                          controller.playQueue(
                                            detail.tracks,
                                            initialIndex: fullIdx >= 0
                                                ? fullIdx
                                                : 0,
                                          );
                                        },
                                      ),
                                    );
                                  },
                                  childCount: filteredTracks.length,
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeroHeader(
    BuildContext context,
    CollectionDetailData detail,
    PlayerController controller, {
    required bool mobile,
    required double width,
  }) {
    final cover = detail.resizedCover(420);
    final colorScheme = context.colorScheme;
    final side = ((width - 400.0) / 25.0 + 184.0).clamp(184.0, 196.0);

    final coverBox = DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShape.all(22),
        shadows: const [
          BoxShadow(
            color: Color(0x36000000),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          width: side,
          height: side,
          child: (cover != null && cover.isNotEmpty)
              ? Image.network(cover, fit: BoxFit.cover)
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
    );

    final metaColumn = Column(
      crossAxisAlignment:
          mobile ? CrossAxisAlignment.center : CrossAxisAlignment.start,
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
        if (detail.description != null && detail.description!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            detail.description!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: mobile ? TextAlign.center : TextAlign.start,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment:
              mobile ? MainAxisAlignment.center : MainAxisAlignment.start,
          spacing: 12,
          children: [
            ElasticPress(
              child: FilledButton(
                onPressed: detail.tracks.isEmpty
                    ? null
                    : () => controller.playQueue(detail.tracks),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    GlyphIcon(MusicGlyphs.play, size: 17),
                    Text('播放全部'),
                  ],
                ),
              ),
            ),
            ElasticPress(
              child: TonalButton(
                label: '随机播放',
                glyph: MusicGlyphs.shuffle,
                onPressed: detail.tracks.isEmpty
                    ? null
                    : () => controller.playQueue(detail.tracks, shuffle: true),
              ),
            ),
          ],
        ),
      ],
    );

    if (mobile) {
      return Column(
        children: [
          coverBox,
          const SizedBox(height: 18),
          metaColumn,
        ],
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
}

class _DetailTrackRow extends StatelessWidget {
  const _DetailTrackRow({
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.isLiked,
    required this.onPlay,
    required this.onLike,
  });

  final int index;
  final Track track;
  final bool isCurrent;
  final bool isLiked;
  final VoidCallback onPlay;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final cover = track.resizedCover(128);

    return PressSurface(
      fill: isCurrent
          ? colorScheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      shape: AppShape.all(14),
      onPressed: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '${index + 1}',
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
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(10),
              child: (cover != null && cover.isNotEmpty)
                  ? Image.network(
                      cover,
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      width: 44,
                      height: 44,
                      color: colorScheme.primary.withValues(alpha: 0.15),
                    ),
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
                        .copyWith(color: isCurrent ? colorScheme.primary : null),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${track.artistNames} · ${track.album.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (track.isVipTrack)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.all(4),
                    side: BorderSide(
                      color: colorScheme.primary.withValues(alpha: 0.5),
                    ),
                  ),
                ),
                child: Text(
                  'VIP',
                  style: AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .copyWith(color: colorScheme.primary),
                ),
              ),
            ElasticPress(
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
    );
  }
}
