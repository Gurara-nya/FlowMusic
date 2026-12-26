import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/music_models.dart';
import '../core/player/player_controller.dart';
import '../features/player/now_playing_page.dart';
import '../ui/ui.dart';
import 'plate.dart';

/// Globally unique persistent optical LiquidGlass Mini-Player capsule.
/// - Floats above `NavigationDock` on mobile root tabs.
/// - Smoothly glides down on `Springs.size` to hug the bottom safe area when
///   `NavigationDock` recedes on subpages or when running on desktop.
/// - Uses `OpenContainer(transition: OpenContainerTransition.zoom)` on the root
///   navigator so tapping morphs the superellipse capsule into full-screen
///   `NowPlayingPage` on iOS 27's 340ms spring, and dragging down/back
///   rubber-band shrinks the page directly back into this exact capsule.
class PersistentMiniPlayerHost extends ConsumerWidget {
  const PersistentMiniPlayerHost({
    super.key,
    required this.visible,
    required this.mobile,
    required this.dockVisible,
  });

  static const double height = 60.0;
  static const double _radius = 28.0;

  final bool visible;
  final bool mobile;
  final bool dockVisible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final bottomGap = dockVisible ? 6.0 : math.max(12.0, safeBottom + 8.0);
    const maxWidth = 640.0;

    return SpringBuilder(
      value: bottomGap,
      spring: Springs.size,
      epsilon: 0.2,
      builder: (context, animatedBottom, child) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          math.max(0, animatedBottom),
        ),
        child: child,
      ),
      child: StackedRise(
        visible: visible,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: OpenContainer<void>(
              transition: OpenContainerTransition.zoom,
              clipBehavior: Clip.none,
              closedShape: AppShape.all(_radius),
              openBuilder: (context, closeAction) =>
                  NowPlayingPage(onClose: closeAction),
              closedBuilder: (context, openAction) => _MiniPlayerGlassCapsule(
                mobile: mobile,
                onOpenNowPlaying: openAction,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniPlayerGlassCapsule extends ConsumerStatefulWidget {
  const _MiniPlayerGlassCapsule({
    required this.mobile,
    required this.onOpenNowPlaying,
  });

  final bool mobile;
  final VoidCallback onOpenNowPlaying;

  @override
  ConsumerState<_MiniPlayerGlassCapsule> createState() =>
      _MiniPlayerGlassCapsuleState();
}

class _MiniPlayerGlassCapsuleState
    extends ConsumerState<_MiniPlayerGlassCapsule> {
  Track? _lastTrack;
  var _pressingBody = false;

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = playback.currentTrack ?? _lastTrack;
    if (playback.currentTrack != null) {
      _lastTrack = playback.currentTrack;
    }
    if (track == null) {
      return const SizedBox(height: PersistentMiniPlayerHost.height);
    }

    final colorScheme = context.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final coverUrl = track.resizedCover(128);
    final liked = playback.isLiked(track);

    // Subtle cover-accent inner tint on the optical glass
    final tintColor = Color.lerp(
      isDark ? const Color(0xFF1A1A22) : const Color(0xFFF6F6FA),
      colorScheme.primary,
      isDark ? 0.16 : 0.10,
    )!.withValues(alpha: isDark ? 0.54 : 0.68);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressingBody = true),
      onTapCancel: () => setState(() => _pressingBody = false),
      onTapUp: (_) => setState(() => _pressingBody = false),
      onTap: widget.onOpenNowPlaying,
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -260) {
          widget.onOpenNowPlaying();
        }
      },
      child: Plate(
        radius: 28,
        isPressed: _pressingBody,
        tintOverride: tintColor,
        padding: const EdgeInsets.fromLTRB(9, 7, 10, 7),
        child: SizedBox(
          height: PersistentMiniPlayerHost.height - 14,
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    // Album artwork thumbnail with superellipse corners
                    ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: SpringSwap(
                          resizes: false,
                          duration: const Duration(milliseconds: 280),
                          child: (coverUrl != null && coverUrl.isNotEmpty)
                              ? Image.network(
                                  coverUrl,
                                  key: ValueKey(coverUrl),
                                  width: 42,
                                  height: 42,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      _artworkPlaceholder(colorScheme),
                                )
                              : _artworkPlaceholder(colorScheme),
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),

                    // Smooth cross-fading Track Title & Artist
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ChangingText(
                            track.name,
                            maxLines: 1,
                            style: AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          const SizedBox(height: 1),
                          ChangingText(
                            track.artistNames,
                            maxLines: 1,
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),

                    // Wide desktop reveals extra Like & Quality controls smoothly
                    SpringReveal(
                      visible: !widget.mobile,
                      axis: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (playback.streamInfo != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: colorScheme.primary.withValues(
                                    alpha: 0.14,
                                  ),
                                  shape: AppShape.all(7),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    playback.streamInfo!.badgeText,
                                    style: AppTextStyle.caption2
                                        .of(context, emphasized: true)
                                        .copyWith(color: colorScheme.primary),
                                  ),
                                ),
                              ),
                            ),
                          _CapsuleIconButton(
                            glyph: liked
                                ? MusicGlyphs.heartSolid
                                : MusicGlyphs.heart,
                            color: liked
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                            tooltip: liked ? '取消喜欢' : '喜欢',
                            onPressed: () => controller.toggleLike(track),
                          ),
                        ],
                      ),
                    ),

                    _CapsuleIconButton(
                      glyph: MusicGlyphs.skipPrevious,
                      tooltip: '上一首',
                      onPressed: controller.previous,
                    ),
                    _CapsulePlayButton(
                      isPlaying: playback.isPlaying,
                      isLoading: playback.isLoading,
                      onPressed: controller.togglePlayPause,
                    ),
                    _CapsuleIconButton(
                      glyph: MusicGlyphs.skipNext,
                      tooltip: '下一首',
                      onPressed: controller.next,
                    ),
                  ],
                ),
              ),
              // Subtle optical progress hairline along the capsule floor
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 2.2,
                    width: double.infinity,
                    child: ColoredBox(
                      color: colorScheme.onSurface.withValues(alpha: 0.10),
                      child: SpringBuilder(
                        value: playback.progressRatio,
                        spring: Springs.size,
                        builder: (context, share, _) => FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: share.clamp(0.0, 1.0),
                          child: ColoredBox(color: colorScheme.primary),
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
    );
  }

  Widget _artworkPlaceholder(ColorScheme colorScheme) {
    return ColoredBox(
      color: colorScheme.primary.withValues(alpha: 0.18),
      child: Center(
        child: GlyphIcon(
          MusicGlyphs.musicNote,
          size: 20,
          color: colorScheme.primary,
        ),
      ),
    );
  }
}

class _CapsuleIconButton extends StatelessWidget {
  const _CapsuleIconButton({
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ElasticPress(
        child: PressSurface(
          fill: Colors.transparent,
          shape: AppShape.circle,
          onPressed: onPressed,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: ChangingGlyph(
                glyph,
                size: 19,
                color: color ?? context.colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CapsulePlayButton extends StatelessWidget {
  const _CapsulePlayButton({
    required this.isPlaying,
    required this.isLoading,
    required this.onPressed,
  });

  final bool isPlaying;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Tooltip(
      message: isPlaying ? '暂停' : '播放',
      child: ElasticPress(
        child: PressSurface(
          fill: colorScheme.primary.withValues(alpha: 0.16),
          shape: AppShape.circle,
          onPressed: onPressed,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: isLoading
                  ? ActivityIndicator(
                      size: 18,
                      color: colorScheme.primary,
                    )
                  : ChangingGlyph(
                      isPlaying ? MusicGlyphs.pause : MusicGlyphs.play,
                      size: 19,
                      color: colorScheme.primary,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
