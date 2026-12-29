import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/music_models.dart';
import '../core/player/player_controller.dart';
import '../features/detail/collection_detail_page.dart';
import '../ui/ui.dart';

/// An anchored collection entry, shared by shelves, library and search results.
class ZoomCollectionTrigger extends StatefulWidget {
  const ZoomCollectionTrigger({
    super.key,
    required this.detailBuilder,
    required this.cardBuilder,
    this.radius = FlowRadius.album,
  });

  final WidgetBuilder detailBuilder;
  final Widget Function(BuildContext context, VoidCallback open) cardBuilder;
  final double radius;

  @override
  State<ZoomCollectionTrigger> createState() => _ZoomCollectionTriggerState();
}

class _ZoomCollectionTriggerState extends State<ZoomCollectionTrigger> {
  final link = ArtworkLink();
  bool _opening = false;
  void _open() {
    if (_opening || ModalRoute.isCurrentOf(context) == false) return;
    final nav = Navigator.of(context);
    final view = nav.context.findRenderObject()! as RenderBox;
    final tile = context.findRenderObject()! as RenderBox;
    final rect =
        link.rect(view, pressed: true) ??
        MatrixUtils.transformRect(
          tile.getTransformTo(view),
          Offset.zero & tile.size,
        );
    final route = ArtworkRoute(
      link: link,
      start: rect,
      radius: widget.radius,
      detail: widget.detailBuilder,
    );
    _opening = true;
    nav.push(route);
    route.completed.whenComplete(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) => ArtworkScope(
    link: link,
    childIsSource: true,
    child: widget.cardBuilder(context, _open),
  );
}

/// Optical Playlist Cover Card with `PressSurface` shimmer (`ink_sparkle.frag`),
/// `ElasticPress` spring feedback, and `ZoomCollectionTrigger` container morph.
class PlaylistZoomCard extends StatelessWidget {
  const PlaylistZoomCard({
    super.key,
    required this.playlist,
    this.width,
    this.compact = false,
  });

  final PlaylistSummary playlist;
  final double? width;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cover = playlist.resizedCover(512);
    final colorScheme = context.colorScheme;

    Widget cardBody(VoidCallback open) {
      return LiftedPress(
        child: PressSurface(
          fill: Colors.transparent,
          shape: AppShape.all(FlowRadius.album),
          onPressed: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ArtworkHero(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: AppShape.all(FlowRadius.album),
                      shadows: const [
                        BoxShadow(
                          color: Color(0x22000000),
                          blurRadius: 14,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(FlowRadius.album),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (cover != null && cover.isNotEmpty)
                            MusicArtwork.network(
                              cover,
                              placeholder: _fallback(colorScheme),
                            )
                          else
                            _fallback(colorScheme),
                          if (playlist.isLikedList)
                            const ColoredBox(
                              color: Color(0x38000000),
                              child: Center(
                                child: GlyphIcon(
                                  MusicGlyphs.heartSolid,
                                  size: 42,
                                  color: Color(0xFFFFFFFF),
                                ),
                              ),
                            ),
                          if (playlist.cornerBadge case final corner?)
                            Positioned(
                              left: 7,
                              top: 7,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: const Color(0xA614151A),
                                    shape: AppShape.full,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    child: Text(
                                      corner,
                                      style: const TextStyle(
                                        color: Color(0xF2FFFFFF),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 4,
                            bottom: 4,
                            child: _PlaylistPlayButton(playlist: playlist),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  playlist.name,
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote.of(context, emphasized: true),
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    playlist.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final trigger = ZoomCollectionTrigger(
      radius: FlowRadius.album,
      detailBuilder: (_) => CollectionDetailPage(
        initialTitle: playlist.name,
        initialSubtitle: playlist.subtitle,
        initialDescription: playlist.description,
        initialCoverUrl: playlist.coverUrl,
        playlistId: playlist.isAlbum ? null : playlist.id,
        albumId: playlist.isAlbum ? playlist.id : null,
        platform: playlist.platform,
      ),
      cardBuilder: (context, open) => cardBody(open),
    );

    if (width != null) {
      return SizedBox(width: width, child: trigger);
    }
    return trigger;
  }

  Widget _fallback(ColorScheme colorScheme) {
    return ColoredBox(
      color: colorScheme.primary.withValues(alpha: 0.16),
      child: Center(
        child: GlyphIcon(
          MusicGlyphs.musicNote,
          size: 32,
          color: colorScheme.primary,
        ),
      ),
    );
  }
}

/// The play overlay owns its hit region. Other taps still open the sleeve.
class _PlaylistPlayButton extends ConsumerStatefulWidget {
  const _PlaylistPlayButton({required this.playlist});
  final PlaylistSummary playlist;
  @override
  ConsumerState<_PlaylistPlayButton> createState() =>
      _PlaylistPlayButtonState();
}

class _PlaylistPlayButtonState extends ConsumerState<_PlaylistPlayButton> {
  bool _busy = false;
  Future<void> _play() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final controller = ref.read(playerControllerProvider.notifier);
      await playShelfPlaylist(
        context,
        controller,
        widget.playlist.id,
        platform: widget.playlist.platform,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '播放${widget.playlist.name}',
    child: GestureDetector(
      key: ValueKey('playlist-play-${widget.playlist.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: _play,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: const Color(0x97000000),
              shape: AppShape.circle,
            ),
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: SpringSwap(
                  resizes: false,
                  alignment: Alignment.center,
                  child: _busy
                      ? const ActivityIndicator(
                          size: 16,
                          color: Color(0xffffffff),
                        )
                      : const GlyphIcon(
                          MusicGlyphs.play,
                          size: 16,
                          color: Color(0xffffffff),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> playShelfPlaylist(
  BuildContext context,
  PlayerController controller,
  int id, {
  MusicPlatformId platform = MusicPlatformId.netease,
}) async {
  final message = await controller.playPlaylist(id, platform: platform);
  if (message != null && context.mounted) {
    BannerHost.maybeOf(context)?.show(message, level: BannerLevel.warning);
  }
}

/// Use the actual page constraint, which excludes the desktop sidebar. Cards
/// in a shelf use a concise caption; the grid and details keep the subtitle.
class PlaylistShelf extends StatelessWidget {
  const PlaylistShelf({
    super.key,
    required this.items,
    required this.inset,
    this.empty,
    this.placeholder,
    this.contentKey,
  });
  final List<PlaylistSummary> items;
  final double inset;
  final Widget? empty;
  final Widget? placeholder;
  final Object? contentKey;

  // Reserve the same number of columns for loading, short responses and
  // later refreshes. A small result should never push the next shelf down.
  static const capacity = 16;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = math.max(1.0, box.maxWidth - inset * 2);
      final waiting = items.isEmpty;
      return ShelfColumns(
        width: width,
        count: capacity,
        ideal: 178,
        maximum: 256,
        // A portrait tablet with the 180 dp rail still fits four cards.
        minimumColumns: width >= 560 ? 4 : 2,
        builder: (context, side) => SizedBox(
          height: side + 9 + MediaQuery.textScalerOf(context).scale(21),
          child: SpringSwap(
            resizes: false,
            fadeThrough: contentKey != null,
            child: waiting && empty != null
                ? empty!
                : Padding(
                    key: ValueKey((waiting, contentKey)),
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: waiting
                          ? const NeverScrollableScrollPhysics()
                          : const BouncingScrollPhysics(),
                      padding: EdgeInsets.zero,
                      itemCount: waiting ? capacity : items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: FlowGeometry.columnGap),
                      itemBuilder: (_, index) => waiting
                          ? Align(
                              alignment: Alignment.topCenter,
                              child: SizedBox.square(
                                dimension: side,
                                child: placeholder,
                              ),
                            )
                          : PlaylistZoomCard(
                              key: ValueKey(
                                (items[index].platform, items[index].id),
                              ),
                              playlist: items[index],
                              compact: true,
                              width: side,
                            ),
                    ),
                  ),
          ),
        ),
      );
    },
  );
}

/// Derive whole columns from the actual body left after system insets and
/// the sidebar. When the column count changes, resize existing children in
/// place rather than replacing an entire shelf with a new grid.
class ShelfColumns extends StatelessWidget {
  const ShelfColumns({
    super.key,
    required this.width,
    required this.count,
    required this.ideal,
    required this.maximum,
    required this.minimumColumns,
    required this.builder,
  });

  final double width, ideal, maximum;
  final int count, minimumColumns;
  final Widget Function(BuildContext, double) builder;

  @override
  Widget build(BuildContext context) {
    final available =
        (width + FlowGeometry.columnGap) / (ideal + FlowGeometry.columnGap);
    final columns = available.round().clamp(
      minimumColumns,
      math.max(minimumColumns, count),
    );
    return SpringBuilder(
      value: columns.toDouble(),
      spring: Springs.size,
      builder: (context, share, _) {
        final side =
            ((width + FlowGeometry.columnGap) / math.max(1.0, share) -
                    FlowGeometry.columnGap)
                .clamp(1.0, maximum);
        return builder(context, side);
      },
    );
  }
}

class PlaylistGrid extends StatelessWidget {
  const PlaylistGrid({super.key, required this.items});
  final List<PlaylistSummary> items;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      return ShelfColumns(
        width: box.maxWidth,
        count: items.length,
        ideal: 174,
        maximum: 256,
        minimumColumns: 2,
        builder: (context, side) => MotionWrap(
          spacing: FlowGeometry.columnGap,
          runSpacing: FlowGeometry.columnGap,
          children: [
            for (final item in items)
              PlaylistZoomCard(
                key: ValueKey((item.platform, item.id)),
                playlist: item,
                width: side,
              ),
          ],
        ),
      );
    },
  );
}
