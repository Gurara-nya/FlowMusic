import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../app/theme.dart';
import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../design_system/fluid_artwork_background.dart';
import '../../ui/ui.dart';
import '../../widgets/plate.dart';
import 'karaoke_lyrics_view.dart';

/// Full-screen Optical LiquidGlass + GPU Fluid Artwork Now Playing Page.
/// - Opened directly via `OpenContainerTransition.zoom` from `PersistentMiniPlayerHost`
///   with rubber-banded follow-finger `DragBack` shrink dismissal!
/// - Uses `LiquidGlassBackdrop` so floating controls genuinely refract & disperse
///   the live `FluidArtworkBackground` (`shaders/artwork_flow.frag`)!
/// - Continuous `PageStage` transitions between Cover / Karaoke Lyrics / Comments / Queue
/// - Interactive spring-swelling glowing scrubber + rubber-band horizontal cover swipe!
class NowPlayingPage extends ConsumerStatefulWidget {
  const NowPlayingPage({
    super.key,
    this.onClose,
  });

  final VoidCallback? onClose;

  @override
  ConsumerState<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends ConsumerState<NowPlayingPage> {
  /// In portrait: 0 = Cover, 1 = Lyrics, 2 = Comments, 3 = Queue.
  /// In split landscape/desktop: right column shows 0 = Lyrics, 1 = Comments, 2 = Queue.
  int _portraitStageIndex = 0;
  int _splitRightIndex = 0;
  Track? _lastShownTrack;

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = playback.currentTrack ?? _lastShownTrack;
    if (playback.currentTrack != null) {
      _lastShownTrack = playback.currentTrack;
    }

    final darkTheme = watchFlowTheme(ref, Brightness.dark);

    if (track == null) {
      return Theme(
        data: darkTheme,
        child: ColoredBox(
          color: const Color(0xFF0A0A0E),
          child: Center(
            child: _GlassCircleButton(
              glyph: AppGlyphs.close,
              tooltip: '关闭',
              onPressed: _close,
            ),
          ),
        ),
      );
    }

    return Theme(
      data: darkTheme,
      child: ColoredBox(
        color: const Color(0xFF09090D),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Layer 0: GPU Fluid Artwork Shader (automatically captured by PrismApp's root LiquidGlassHost!)
            Stack(
              fit: StackFit.expand,
              children: [
                FluidArtworkBackground(
                  artworkUrl: track.resizedCover(512),
                  playing: playback.isPlaying,
                  forceDark: true,
                ),
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x22000000),
                          Color(0x10000000),
                          Color(0x48000000),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // Layer 1: Responsive Single-Column Portrait or Split 2-Column Stage
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isSplit =
                      constraints.maxWidth >= 720 ||
                      constraints.maxWidth > constraints.maxHeight;

                  if (isSplit) {
                    return _buildSplitStage(
                      context: context,
                      constraints: constraints,
                      playback: playback,
                      controller: controller,
                      track: track,
                    );
                  }
                  return _buildPortraitStage(
                    context: context,
                    constraints: constraints,
                    playback: playback,
                    controller: controller,
                    track: track,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortraitStage({
    required BuildContext context,
    required BoxConstraints constraints,
    required PlaybackState playback,
    required PlayerController controller,
    required Track track,
  }) {
    final coverSide = (constraints.maxWidth - 56).clamp(180.0, 356.0);
    final showingSubPane = _portraitStageIndex != 0;

    return Column(
      children: [
        // Top optical header bar
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
          child: Row(
            children: [
              _GlassCircleButton(
                glyph: AppGlyphs.chevronDown,
                tooltip: '收起播放页',
                onPressed: _close,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SpringFade(
                  visible: showingSubPane,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _portraitStageIndex = 0),
                    child: Row(
                      children: [
                        ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(10),
                          child: _buildNetworkCover(track, 38),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ChangingText(
                                track.name,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Color(0xFFFFFFFF),
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              ChangingText(
                                track.artistNames,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Color(0xA8FFFFFF),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _OpticalQualityMenuButton(
                playback: playback,
                controller: controller,
              ),
            ],
          ),
        ),

        // Continuous PageStage (Cover / Karaoke Lyrics / Hot Comments / Queue)
        Expanded(
          child: PageStage(
            index: _portraitStageIndex,
            itemCount: 4,
            axis: Axis.horizontal,
            distance: 28,
            pageBuilder: (context, index, active) => switch (index) {
              0 => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _SwipeableBreathingArtwork(
                      track: track,
                      side: coverSide,
                      isPlaying: playback.isPlaying,
                      onTap: () => setState(() => _portraitStageIndex = 1),
                      onSwipeNext: controller.next,
                      onSwipePrevious: controller.previous,
                    ),
                    const SizedBox(height: 28),
                    _buildTitleAndLikeRow(track, playback, controller),
                  ],
                ),
              ),
              1 => const KaraokeLyricsView(compactAlignment: true),
              2 => _CommentsPane(playback: playback),
              _ => _QueuePane(playback: playback, controller: controller),
            },
          ),
        ),

        SpringReveal(
          visible: playback.errorMessage != null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text(
              playback.errorMessage ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFFFB4AB),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),

        // Scrubber + Optical Transport + Liquid Goo Mode Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
          child: Column(
            children: [
              _GlowingFluidScrubber(
                playback: playback,
                onSeek: controller.seek,
              ),
              const SizedBox(height: 10),
              _buildTransportControls(playback, controller, scale: 1.0),
              const SizedBox(height: 14),
              _OpticalModeSegmentedPill(
                selectedIndex: _portraitStageIndex,
                items: const [
                  (MusicGlyphs.album, '封面'),
                  (MusicGlyphs.lyrics, '歌词'),
                  (MusicGlyphs.comments, '热评'),
                  (MusicGlyphs.queue, '队列'),
                ],
                onSelect: (idx) => setState(() => _portraitStageIndex = idx),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSplitStage({
    required BuildContext context,
    required BoxConstraints constraints,
    required PlaybackState playback,
    required PlayerController controller,
    required Track track,
  }) {
    final isTightLandscape = constraints.maxHeight < 480;
    final coverSide = isTightLandscape
        ? (constraints.maxHeight * 0.40).clamp(108.0, 196.0)
        : (constraints.maxHeight * 0.45).clamp(180.0, 336.0);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
          child: Row(
            children: [
              _GlassCircleButton(
                glyph: AppGlyphs.chevronDown,
                tooltip: '收起播放页',
                onPressed: _close,
              ),
              const Spacer(),
              _OpticalModeSegmentedPill(
                selectedIndex: _splitRightIndex,
                items: const [
                  (MusicGlyphs.lyrics, '歌词'),
                  (MusicGlyphs.comments, '热评'),
                  (MusicGlyphs.queue, '队列'),
                ],
                onSelect: (idx) => setState(() => _splitRightIndex = idx),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: [
              // Left Column: Breathing Swipeable Artwork + Scrubber + Transport + Volume
              Expanded(
                flex: 46,
                child: Center(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: constraints.maxWidth > 1020 ? 48 : 24,
                      vertical: 8,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SwipeableBreathingArtwork(
                            track: track,
                            side: coverSide,
                            isPlaying: playback.isPlaying,
                            onSwipeNext: controller.next,
                            onSwipePrevious: controller.previous,
                          ),
                          SizedBox(height: isTightLandscape ? 12 : 24),
                          _buildTitleAndLikeRow(track, playback, controller),
                          SpringReveal(
                            visible: playback.errorMessage != null,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                playback.errorMessage ?? '',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFFFB4AB),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: isTightLandscape ? 8 : 16),
                          _GlowingFluidScrubber(
                            playback: playback,
                            onSeek: controller.seek,
                          ),
                          SizedBox(height: isTightLandscape ? 6 : 12),
                          _buildTransportControls(
                            playback,
                            controller,
                            scale: isTightLandscape ? 0.88 : 1.0,
                          ),
                          if (!isTightLandscape) ...[
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                const GlyphIcon(
                                  MusicGlyphs.volume,
                                  size: 18,
                                  color: Color(0xA8FFFFFF),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _GlowingInlineBar(
                                    value: playback.volume,
                                    onChanged: controller.setVolume,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                _OpticalQualityMenuButton(
                                  playback: playback,
                                  controller: controller,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Right Column: Continuous PageStage (Karaoke Lyrics / Hot Comments / Queue)
              Expanded(
                flex: 54,
                child: PageStage(
                  index: _splitRightIndex,
                  itemCount: 3,
                  axis: Axis.vertical,
                  distance: 24,
                  pageBuilder: (context, index, active) => switch (index) {
                    0 => KaraokeLyricsView(compactAlignment: isTightLandscape),
                    1 => _CommentsPane(playback: playback),
                    _ => _QueuePane(
                      playback: playback,
                      controller: controller,
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTitleAndLikeRow(
    Track track,
    PlaybackState playback,
    PlayerController controller,
  ) {
    final liked = playback.isLiked(track);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChangingText(
                track.name,
                maxLines: 1,
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.35,
                ),
              ),
              const SizedBox(height: 3),
              ChangingText(
                '${track.artistNames} · ${track.album.name}',
                maxLines: 1,
                style: const TextStyle(
                  color: Color(0xB8FFFFFF),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _GlassCircleButton(
          glyph: liked ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
          color: liked ? const Color(0xFFFF6B6B) : const Color(0xFFFFFFFF),
          tooltip: liked ? '取消喜欢' : '喜欢',
          onPressed: () {
            HapticFeedback.lightImpact();
            controller.toggleLike(track);
          },
        ),
      ],
    );
  }

  Widget _buildTransportControls(
    PlaybackState playback,
    PlayerController controller, {
    required double scale,
  }) {
    final modeGlyph = switch (playback.repeatMode) {
      PlaybackRepeatMode.loopAll => MusicGlyphs.repeat,
      PlaybackRepeatMode.repeatOne => MusicGlyphs.repeatOne,
      PlaybackRepeatMode.shuffle => MusicGlyphs.shuffle,
    };

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _TransportGlowIcon(
          glyph: modeGlyph,
          size: 21 * scale,
          boxSize: 42 * scale,
          alpha: 0.80,
          tooltip: playback.repeatMode.label,
          onPressed: controller.cycleRepeatMode,
        ),
        _TransportGlowIcon(
          glyph: MusicGlyphs.skipPrevious,
          size: 28 * scale,
          boxSize: 48 * scale,
          tooltip: '上一首',
          onPressed: controller.previous,
        ),
        _PrimaryOpticalPlayButton(
          isPlaying: playback.isPlaying,
          isLoading: playback.isLoading,
          diameter: 66 * scale,
          onPressed: controller.togglePlayPause,
        ),
        _TransportGlowIcon(
          glyph: MusicGlyphs.skipNext,
          size: 28 * scale,
          boxSize: 48 * scale,
          tooltip: '下一首',
          onPressed: controller.next,
        ),
        _TransportGlowIcon(
          glyph: MusicGlyphs.queue,
          size: 21 * scale,
          boxSize: 42 * scale,
          alpha: 0.82,
          tooltip: '播放队列',
          onPressed: () {
            setState(() {
              _portraitStageIndex = 3;
              _splitRightIndex = 2;
            });
          },
        ),
      ],
    );
  }
}

/// Interactive rubber-band horizontal swipe + velocity-preserving spring breathing
/// album cover (`1.0` playing <-> `0.88` paused).
class _SwipeableBreathingArtwork extends StatefulWidget {
  const _SwipeableBreathingArtwork({
    required this.track,
    required this.side,
    required this.isPlaying,
    required this.onSwipeNext,
    required this.onSwipePrevious,
    this.onTap,
  });

  final Track track;
  final double side;
  final bool isPlaying;
  final VoidCallback onSwipeNext;
  final VoidCallback onSwipePrevious;
  final VoidCallback? onTap;

  @override
  State<_SwipeableBreathingArtwork> createState() =>
      _SwipeableBreathingArtworkState();
}

class _SwipeableBreathingArtworkState extends State<_SwipeableBreathingArtwork>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _clock = StepClock();
  final _dragX = SpringScalar();
  var _dragging = false;

  void _onTick(Duration elapsed) {
    final dt = _clock.advance(elapsed);
    if (!_dragX.step(dt, Springs.lively, epsilon: 0.25)) {
      _ticker.stop();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coverUrl = widget.track.resizedCover(512);

    return GestureDetector(
      onTap: widget.onTap,
      onHorizontalDragStart: (_) {
        _ticker.stop();
        setState(() => _dragging = true);
      },
      onHorizontalDragUpdate: (details) {
        final room = widget.side * 0.36;
        final raw = _dragX.x + details.delta.dx;
        setState(() {
          _dragX.x = raw.abs() <= room ? raw : _dragX.x + details.delta.dx * 0.32;
        });
      },
      onHorizontalDragCancel: () {
        _dragging = false;
        _clock.reset();
        _ticker.start();
      },
      onHorizontalDragEnd: (details) {
        _dragging = false;
        final v = details.primaryVelocity ?? 0.0;
        final projected = _dragX.x + v * 0.09;
        if (projected < -68) {
          HapticFeedback.mediumImpact();
          widget.onSwipeNext();
        } else if (projected > 68) {
          HapticFeedback.mediumImpact();
          widget.onSwipePrevious();
        }
        _dragX.v = v.clamp(-1800.0, 1800.0);
        _clock.reset();
        _ticker.start();
      },
      child: SpringBuilder(
        value: widget.isPlaying && !_dragging ? 1.0 : 0.89,
        spring: Springs.lively,
        builder: (context, scale, child) {
          final shadowSpread = ((scale - 0.89) / 0.11).clamp(0.0, 1.2);
          return Transform.translate(
            offset: Offset(_dragX.x, 0),
            child: Transform.rotate(
              angle: _dragX.x * 0.00055,
              child: Transform.scale(
                scale: scale,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: AppShape.all(24),
                    shadows: [
                      BoxShadow(
                        color: const Color(0xFF000000).withValues(
                          alpha: 0.24 + 0.22 * shadowSpread.clamp(0.0, 1.0),
                        ),
                        blurRadius: 22 + 22 * shadowSpread.clamp(0.0, 1.0),
                        offset: Offset(0, 10 + 10 * shadowSpread.clamp(0.0, 1.0)),
                      ),
                    ],
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            width: widget.side,
            height: widget.side,
            child: SpringSwap(
              resizes: false,
              duration: const Duration(milliseconds: 340),
              child: (coverUrl != null && coverUrl.isNotEmpty)
                  ? Image.network(
                      coverUrl,
                      key: ValueKey(coverUrl),
                      width: widget.side,
                      height: widget.side,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _coverFallback(widget.side),
                    )
                  : _coverFallback(widget.side),
            ),
          ),
        ),
      ),
    );
  }

  Widget _coverFallback(double side) {
    return Container(
      width: side,
      height: side,
      color: const Color(0x33FFFFFF),
      child: const Center(
        child: GlyphIcon(
          MusicGlyphs.musicNote,
          size: 48,
          color: Color(0x88FFFFFF),
        ),
      ),
    );
  }
}

/// Tactile Liquid-Light Progress Scrubber:
/// Swells smoothly on press/drag (`5.5dp` -> `11.5dp`) with luminous bloom glow!
class _GlowingFluidScrubber extends StatefulWidget {
  const _GlowingFluidScrubber({
    required this.playback,
    required this.onSeek,
  });

  final PlaybackState playback;
  final ValueChanged<Duration> onSeek;

  @override
  State<_GlowingFluidScrubber> createState() => _GlowingFluidScrubberState();
}

class _GlowingFluidScrubberState extends State<_GlowingFluidScrubber> {
  double? _scrubRatio;
  bool _interacting = false;

  void _updateFromLocalX(double dx, double width) {
    if (width <= 0) return;
    setState(() {
      _scrubRatio = (dx / width).clamp(0.0, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = widget.playback.duration.inMilliseconds;
    final ratio = (_scrubRatio ?? widget.playback.progressRatio).clamp(0.0, 1.0);
    final shownMs = (ratio * totalMs).round();

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  setState(() => _interacting = true);
                  _updateFromLocalX(d.localPosition.dx, width);
                },
                onTapUp: (d) {
                  final r = (d.localPosition.dx / math.max(width, 1)).clamp(
                    0.0,
                    1.0,
                  );
                  setState(() {
                    _interacting = false;
                    _scrubRatio = null;
                  });
                  if (totalMs > 0) {
                    widget.onSeek(
                      Duration(milliseconds: (r * totalMs).round()),
                    );
                  }
                },
                onHorizontalDragStart: (d) {
                  HapticFeedback.selectionClick();
                  setState(() => _interacting = true);
                  _updateFromLocalX(d.localPosition.dx, width);
                },
                onHorizontalDragUpdate: (d) =>
                    _updateFromLocalX(d.localPosition.dx, width),
                onHorizontalDragEnd: (_) {
                  final committed = _scrubRatio;
                  setState(() {
                    _interacting = false;
                    _scrubRatio = null;
                  });
                  if (committed != null && totalMs > 0) {
                    widget.onSeek(
                      Duration(milliseconds: (committed * totalMs).round()),
                    );
                  }
                },
                onHorizontalDragCancel: () {
                  setState(() {
                    _interacting = false;
                    _scrubRatio = null;
                  });
                },
                child: SizedBox(
                  height: 28,
                  width: double.infinity,
                  child: SpringBuilder(
                    value: _interacting ? 1.0 : 0.0,
                    spring: Springs.lively,
                    builder: (context, swell, _) => CustomPaint(
                      painter: _GlowingTrackPainter(
                        ratio: ratio,
                        swell: swell.clamp(0.0, 1.3),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Text(
                _formatMs(shownMs),
                style: const TextStyle(
                  color: Color(0xB2FFFFFF),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (widget.playback.streamInfo?.isTrial == true)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: ShapeDecoration(
                    color: const Color(0xBFEC4949),
                    shape: AppShape.all(5),
                  ),
                  child: const Text(
                    '试听片段',
                    style: TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Text(
                _formatMs(totalMs),
                style: const TextStyle(
                  color: Color(0xB2FFFFFF),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _formatMs(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 359999);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class _GlowingInlineBar extends StatefulWidget {
  const _GlowingInlineBar({
    required this.value,
    required this.onChanged,
  });

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_GlowingInlineBar> createState() => _GlowingInlineBarState();
}

class _GlowingInlineBarState extends State<_GlowingInlineBar> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = math.max(1.0, constraints.maxWidth);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            setState(() => _active = true);
            widget.onChanged((d.localPosition.dx / w).clamp(0.0, 1.0));
          },
          onTapUp: (_) => setState(() => _active = false),
          onHorizontalDragStart: (d) {
            setState(() => _active = true);
            widget.onChanged((d.localPosition.dx / w).clamp(0.0, 1.0));
          },
          onHorizontalDragUpdate: (d) =>
              widget.onChanged((d.localPosition.dx / w).clamp(0.0, 1.0)),
          onHorizontalDragEnd: (_) => setState(() => _active = false),
          onHorizontalDragCancel: () => setState(() => _active = false),
          child: SizedBox(
            height: 24,
            child: SpringBuilder(
              value: _active ? 1.0 : 0.0,
              spring: Springs.lively,
              builder: (context, swell, _) => CustomPaint(
                painter: _GlowingTrackPainter(
                  ratio: widget.value.clamp(0.0, 1.0),
                  swell: swell.clamp(0.0, 1.2),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GlowingTrackPainter extends CustomPainter {
  const _GlowingTrackPainter({
    required this.ratio,
    required this.swell,
  });

  final double ratio;
  final double swell;

  @override
  void paint(Canvas canvas, Size size) {
    final trackH = 5.2 + 5.6 * swell;
    final cy = size.height / 2.0;
    final radius = Radius.circular(trackH / 2.0);
    final trackRect = Rect.fromLTWH(0, cy - trackH / 2.0, size.width, trackH);

    // Translucent glass groove
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      Paint()..color = const Color(0x38FFFFFF),
    );

    final fillW = math.max(trackH, size.width * ratio);
    if (ratio > 0.002) {
      final fillRect = Rect.fromLTWH(0, cy - trackH / 2.0, fillW, trackH);

      // Optical halo glow when pressed/dragged
      if (swell > 0.02) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(fillRect, radius),
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, (0.42 * swell).clamp(0, 1))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
        );
      }

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          fillRect,
          radius,
        ),
        Paint()
          ..color = Color.fromRGBO(
            255,
            255,
            255,
            (0.84 + 0.16 * swell).clamp(0.0, 1.0),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GlowingTrackPainter oldDelegate) =>
      oldDelegate.ratio != ratio || oldDelegate.swell != swell;
}

class _GlassCircleButton extends StatefulWidget {
  const _GlassCircleButton({
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.color = const Color(0xFFFFFFFF),
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;

  @override
  State<_GlassCircleButton> createState() => _GlassCircleButtonState();
}

class _GlassCircleButtonState extends State<_GlassCircleButton> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: ElasticPress(
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: Plate(
            radius: null,
            isPressed: _pressed,
            padding: EdgeInsets.zero,
            tintOverride: const Color(0x38202028),
            child: SizedBox.square(
              dimension: 40,
              child: Center(
                child: ChangingGlyph(
                  widget.glyph,
                  size: 19,
                  color: widget.color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryOpticalPlayButton extends StatefulWidget {
  const _PrimaryOpticalPlayButton({
    required this.isPlaying,
    required this.isLoading,
    required this.diameter,
    required this.onPressed,
  });

  final bool isPlaying;
  final bool isLoading;
  final double diameter;
  final VoidCallback onPressed;

  @override
  State<_PrimaryOpticalPlayButton> createState() =>
      _PrimaryOpticalPlayButtonState();
}

class _PrimaryOpticalPlayButtonState extends State<_PrimaryOpticalPlayButton> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    return ElasticPress(
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onPressed();
        },
        child: Plate(
          radius: null,
          isPressed: _pressed,
          padding: EdgeInsets.zero,
          tintOverride: const Color(0x42FFFFFF),
          child: SizedBox(
            width: widget.diameter,
            height: widget.diameter,
            child: Center(
              child: widget.isLoading
                  ? const ActivityIndicator(
                      size: 26,
                      color: Color(0xFFFFFFFF),
                    )
                  : ChangingGlyph(
                      widget.isPlaying ? MusicGlyphs.pause : MusicGlyphs.play,
                      size: widget.diameter * 0.44,
                      color: const Color(0xFFFFFFFF),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TransportGlowIcon extends StatelessWidget {
  const _TransportGlowIcon({
    required this.glyph,
    required this.size,
    required this.boxSize,
    required this.tooltip,
    required this.onPressed,
    this.alpha = 1.0,
  });

  final Glyph glyph;
  final double size;
  final double boxSize;
  final String tooltip;
  final VoidCallback onPressed;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ElasticPress(
        child: PressSurface(
          fill: const Color(0x00000000),
          shape: AppShape.circle,
          inkColor: const Color(0x45FFFFFF),
          onPressed: onPressed,
          child: SizedBox(
            width: boxSize,
            height: boxSize,
            child: Center(
              child: ChangingGlyph(
                glyph,
                size: size,
                color: const Color(0xFFFFFFFF).withValues(alpha: alpha),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin optical LiquidGlass PopupMenu for switching AudioQualityLevel.
class _OpticalQualityMenuButton extends StatelessWidget {
  const _OpticalQualityMenuButton({
    required this.playback,
    required this.controller,
  });

  final PlaybackState playback;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final badge = playback.streamInfo?.badgeText ?? '极高 320k';
    final currentQuality =
        playback.streamInfo?.quality ?? AudioQualityLevel.exhigh;

    return PopupAnchor(
      bare: true,
      targetBuilder: (open) => ElasticPress(
        child: GestureDetector(
          onTap: open,
          child: Plate(
            radius: null,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            tintOverride: const Color(0x38202028),
            child: Text(
              badge,
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
      popupBuilder: (_) => PopupMenu(
        items: [
          for (final q in AudioQualityLevel.values.reversed)
            PopupMenuItem(
              label: '${q.label} · ${q.badge}',
              checked: q == currentQuality,
              onPressed: () => controller.switchQuality(q),
            ),
        ],
      ),
    );
  }
}

/// Optical LiquidGlass pill mode switcher with continuous spring indicator!
class _OpticalModeSegmentedPill extends StatelessWidget {
  const _OpticalModeSegmentedPill({
    required this.selectedIndex,
    required this.items,
    required this.onSelect,
  });

  final int selectedIndex;
  final List<(Glyph, String)> items;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    const cellW = 74.0;
    const cellH = 34.0;

    return Plate(
      radius: null,
      padding: const EdgeInsets.all(3),
      tintOverride: const Color(0x381E1E28),
      child: SizedBox(
        width: cellW * items.length,
        height: cellH,
        child: Stack(
          children: [
            SpringBuilder(
              value: selectedIndex.toDouble(),
              spring: Springs.page,
              builder: (context, idx, child) => Positioned(
                left: idx * cellW,
                top: 0,
                bottom: 0,
                width: cellW,
                child: child!,
              ),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: const Color(0x38FFFFFF),
                  shape: AppShape.full,
                ),
              ),
            ),
            Row(
              children: [
                for (final (i, item) in items.indexed)
                  SizedBox(
                    width: cellW,
                    height: cellH,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (i != selectedIndex) {
                          HapticFeedback.selectionClick();
                          onSelect(i);
                        }
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 5,
                        children: [
                          GlyphIcon(
                            item.$1,
                            size: 15,
                            color: const Color(0xFFFFFFFF),
                          ),
                          Text(
                            item.$2,
                            style: const TextStyle(
                              color: Color(0xFFFFFFFF),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CommentsPane extends StatelessWidget {
  const _CommentsPane({required this.playback});

  final PlaybackState playback;

  @override
  Widget build(BuildContext context) {
    if (playback.isLoadingComments) {
      return const Center(
        child: ActivityIndicator(size: 24, color: Color(0xCCFFFFFF)),
      );
    }
    if (playback.comments.isEmpty) {
      return const Center(
        child: Text(
          '暂无热门评论',
          style: TextStyle(color: Color(0xB2FFFFFF), fontSize: 15),
        ),
      );
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 36),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 96.0,
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final c = playback.comments[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DecoratedBox(
                    decoration: const ShapeDecoration(
                      color: Color(0x1CFFFFFF),
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.all(Radius.circular(18)),
                        side: BorderSide(color: Color(0x1EFFFFFF)),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ClipOval(
                                child: c.avatarUrl != null
                                    ? Image.network(
                                        c.avatarUrl!,
                                        width: 28,
                                        height: 28,
                                        fit: BoxFit.cover,
                                      )
                                    : Container(
                                        width: 28,
                                        height: 28,
                                        color: const Color(0x33FFFFFF),
                                      ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  c.userName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFFFFFF),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const GlyphIcon(
                                MusicGlyphs.heart,
                                size: 13,
                                color: Color(0x99FFFFFF),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${c.likedCount}',
                                style: const TextStyle(
                                  color: Color(0x99FFFFFF),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Text(
                            c.content,
                            style: const TextStyle(
                              color: Color(0xEBFFFFFF),
                              fontSize: 14,
                              height: 1.45,
                            ),
                          ),
                          if (c.timeText.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              c.timeText,
                              style: const TextStyle(
                                color: Color(0x75FFFFFF),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
              childCount: playback.comments.length,
            ),
          ),
        ),
      ],
    );
  }
}

class _QueuePane extends StatelessWidget {
  const _QueuePane({
    required this.playback,
    required this.controller,
  });

  final PlaybackState playback;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 36),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 62.0,
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = playback.queue[index];
                final isCurrent = index == playback.currentIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: PressSurface(
                    fill: isCurrent
                        ? const Color(0x28FFFFFF)
                        : const Color(0x00000000),
                    shape: AppShape.all(14),
                    inkColor: const Color(0x40FFFFFF),
                    onPressed: () => controller.jumpToIndex(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(9),
                            child: _buildNetworkCover(item, 42),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isCurrent
                                        ? const Color(0xFFFF8A8A)
                                        : const Color(0xFFFFFFFF),
                                    fontWeight: isCurrent
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0x9EFFFFFF),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            item.formattedDuration,
                            style: const TextStyle(
                              color: Color(0x85FFFFFF),
                              fontSize: 12,
                              fontFeatures: [ui.FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
              childCount: playback.queue.length,
            ),
          ),
        ),
      ],
    );
  }
}

Widget _buildNetworkCover(Track track, double size) {
  final url = track.resizedCover(256);
  if (url == null || url.isEmpty) {
    return Container(
      width: size,
      height: size,
      color: const Color(0x33FFFFFF),
      child: const Center(
        child: GlyphIcon(
          MusicGlyphs.musicNote,
          size: 18,
          color: Color(0x88FFFFFF),
        ),
      ),
    );
  }
  return Image.network(
    url,
    width: size,
    height: size,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => Container(
      width: size,
      height: size,
      color: const Color(0x33FFFFFF),
      child: const Center(
        child: GlyphIcon(
          MusicGlyphs.musicNote,
          size: 18,
          color: Color(0x88FFFFFF),
        ),
      ),
    ),
  );
}
