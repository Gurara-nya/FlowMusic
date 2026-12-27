import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/models/music_models.dart';
import '../core/player/playback_timeline.dart';
import '../core/player/player_controller.dart';
import '../ui/motion/spring.dart';
import '../ui/icons/icons.dart';
import '../ui/flow_geometry.dart';
import 'music_artwork.dart';

/// The sleeve always owns its box. A small playback indicator appears on
/// that same surface without shifting the title or changing the row height.
class TrackArtwork extends StatelessWidget {
  const TrackArtwork({
    super.key,
    required this.track,
    required this.current,
    this.side = FlowGeometry.thumb,
    this.radius = FlowRadius.thumbnail,
  });
  final Track track;
  final bool current;
  final double side, radius;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: side,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MusicArtwork.network(
              track.resizedCover(128),
              placeholder: ColoredBox(
                color: scheme.primary.withValues(alpha: .14),
                child: Center(
                  child: GlyphIcon(
                    MusicGlyphs.musicNote,
                    size: side * .45,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            IgnorePointer(child: _NowPlayingMark(selected: current)),
          ],
        ),
      ),
    );
  }
}

class _NowPlayingMark extends ConsumerWidget {
  const _NowPlayingMark({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active =
        selected &&
        ref.watch(playerControllerProvider.select((s) => s.isPlaying));
    final timeline = ref.read(playerControllerProvider.notifier).timeline;
    final moving =
        active &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: active ? '正在播放' : null,
      child: RepaintBoundary(
        child: SpringBuilder(
          value: active ? 1 : 0,
          spring: Springs.transition,
          builder: (context, amount, _) => CustomPaint(
            painter: _PlaybackBars(timeline, amount.clamp(0.0, 1.0), moving),
            willChange: moving,
          ),
        ),
      ),
    );
  }
}

/// A visual playing-state cue, not an audio-level meter. Only a visible
/// current row listens to the existing rail clock. No extra frame ticker.
class _PlaybackBars extends CustomPainter {
  _PlaybackBars(this.clock, this.amount, this.moving)
    : super(repaint: moving ? clock : null);
  final PlaybackTimeline clock;
  final double amount;
  final bool moving;
  @override
  void paint(Canvas canvas, Size size) {
    if (amount <= .001 || size.isEmpty) return;
    final time = clock.value * .001;
    final length = size.shortestSide;
    final paint = Paint()
      ..color = const Color(0xff000000).withValues(alpha: .42 * amount);
    canvas.drawRect(Offset.zero & size, paint);
    paint
      ..color = const Color(0xffffffff).withValues(alpha: amount)
      ..strokeWidth = length * .061
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      final wave = math.sin(time * (4.1 + i * .43) + i * 2.15);
      final height = (.066 + .14 * wave * wave) * length * amount;
      final at = Offset(
        size.width * .5 + (i - 1.5) * length * .125,
        size.height * .5,
      );
      canvas.drawLine(at.translate(0, -height), at.translate(0, height), paint);
    }
  }

  @override
  bool shouldRepaint(_PlaybackBars old) =>
      old.amount != amount || old.moving != moving || old.clock != clock;
}
