import 'dart:math' as math;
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
  final _revealed = <int>{};
  bool? _manualCoverFlowOverride;
  final _tracks = PullDownController();
  final _information = PullDownController();

  @override
  void dispose() {
    _tracks.dispose();
    _information.dispose();
    super.dispose();
  }

  // The list endpoint and the detail endpoint may use different CDN hosts.
  // Anchor the entire route, its color and the return flight to the image the
  // user actually pressed. A late metadata response mustn't replace it.
  String? get _sleeve =>
      resizeNeteaseImage(widget.initialCoverUrl, 512) ??
      _detail?.resizedCover(512);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (widget.preloadedDetail != null) {
      _detail = widget.preloadedDetail;
      _loading = false;
      _extractPalette(_sleeve);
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
      _extractPalette(_sleeve);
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

    final playback = ref.watch(libraryPresentationProvider);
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
    final headerPad = context.listInsets.margin;
    final listPad = headerPad;

    return Scaffold(
      title: displayDetail.title,
      isLoading: false,
      searchState:
          (detail != null && detail.tracks.length > 4 && !showCoverFlow)
          ? AppBarSearchState(onSearch: (q) => setState(() => _filterQuery = q))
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
                    TonalButton(label: '重试', onPressed: _loadData),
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

              SpringSwap(
                resizes: false,
                fadeThrough: true,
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
                              controller.selectTrack(detail.tracks, idx);
                            }
                          },
                          onPlay: (item) {
                            final idx = detail.tracks.indexWhere(
                              (t) => '${t.id}' == item.id,
                            );
                            if (idx >= 0) {
                              controller.selectTrack(detail.tracks, idx);
                            }
                          },
                        ),
                      )
                    : _CollectionLayout(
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
                            : _songs(
                                displayDetail,
                                filteredTracks,
                                playback,
                                controller,
                                EdgeInsets.fromLTRB(
                                  listPad,
                                  0,
                                  listPad,
                                  bottomPad,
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

  Widget _songs(
    CollectionDetailData detail,
    List<Track> tracks,
    PlaybackState playback,
    PlayerController controller,
    EdgeInsets padding,
  ) => SliverPadding(
    padding: padding,
    sliver: SuperSliverList(
      extentEstimation: (index, _) => 62.0,
      delegate: SliverChildBuilderDelegate((context, index) {
        final track = tracks[index];
        return SpringBuilder(
          key: ValueKey((track.id, index)),
          from: _revealed.add(track.id) ? 0 : 1,
          value: 1,
          spring: Springs.fade,
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
          child: _DetailTrackRow(
            index: index,
            track: track,
            isCurrent: playback.currentTrack?.id == track.id,
            isLiked: playback.isLiked(track),
            onLike: () => controller.toggleLike(track),
            onPlay: () {
              final position = identical(tracks, detail.tracks)
                  ? index
                  : detail.tracks.indexOf(track);
              if (position >= 0) {
                controller.selectTrack(detail.tracks, position);
              }
            },
          ),
        );
      }, childCount: tracks.length),
    ),
  );

  Widget _buildHeroHeader(
    BuildContext context,
    CollectionDetailData detail,
    PlayerController controller, {
    required bool mobile,
    required double width,
    double? artSide,
  }) {
    final cover = _sleeve;
    final colorScheme = context.colorScheme;
    final side =
        artSide ??
        (mobile
            ? (width * .47).clamp(164.0, 222.0)
            : (width * .34).clamp(188.0, 264.0));

    final coverBox = ArtworkHero(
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
        Wrap(
          alignment: mobile ? WrapAlignment.center : WrapAlignment.start,
          spacing: 12,
          runSpacing: 10,
          children: [
            LiftedPress(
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
            LiftedPress(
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

    return PressSurface(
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
    );
  }
}
