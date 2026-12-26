import 'package:flutter/widgets.dart';

import '../core/models/music_models.dart';
import '../features/detail/collection_detail_page.dart';
import '../ui/ui.dart';

/// Single unbroken `OpenContainerTransition.zoom` trigger across both mobile
/// and desktop widths so resizing across breakpoints never unmounts/rebuilds
/// the card subtree, while morphing directly from the superellipse cover into
/// `CollectionDetailPage` inside the tab's stage.
class ZoomCollectionTrigger extends StatelessWidget {
  const ZoomCollectionTrigger({
    super.key,
    required this.detailBuilder,
    required this.cardBuilder,
    this.radius = 20,
  });

  final WidgetBuilder detailBuilder;
  final Widget Function(BuildContext context, VoidCallback open) cardBuilder;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return OpenContainer<void>(
      transition: OpenContainerTransition.zoom,
      clipBehavior: Clip.none,
      closedShape: AppShape.all(radius),
      openBuilder: (context, _) => detailBuilder(context),
      closedBuilder: (context, openAction) => cardBuilder(context, openAction),
    );
  }
}

/// Optical Playlist Cover Card with `PressSurface` shimmer (`ink_sparkle.frag`),
/// `ElasticPress` spring feedback, and `ZoomCollectionTrigger` container morph.
class PlaylistZoomCard extends StatelessWidget {
  const PlaylistZoomCard({
    super.key,
    required this.playlist,
    this.width,
  });

  final PlaylistSummary playlist;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final cover = playlist.resizedCover(384);
    final colorScheme = context.colorScheme;

    Widget cardBody(VoidCallback open) {
      return ElasticPress(
        child: PressSurface(
          fill: Colors.transparent,
          shape: AppShape.all(20),
          onPressed: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: AppShape.all(20),
                    shadows: const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(20),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (cover != null && cover.isNotEmpty)
                          Image.network(
                            cover,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _fallback(colorScheme),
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
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: const Color(0x88000000),
                              shape: AppShape.circle,
                            ),
                            child: const SizedBox(
                              width: 32,
                              height: 32,
                              child: Center(
                                child: GlyphIcon(
                                  MusicGlyphs.play,
                                  size: 16,
                                  color: Color(0xFFFFFFFF),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  playlist.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote.of(context, emphasized: true),
                ),
              ),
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
          ),
        ),
      );
    }

    final trigger = ZoomCollectionTrigger(
      radius: 20,
      detailBuilder: (_) => CollectionDetailPage(
        initialTitle: playlist.name,
        initialSubtitle: playlist.subtitle,
        initialDescription: playlist.description,
        initialCoverUrl: playlist.coverUrl,
        playlistId: playlist.id,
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
