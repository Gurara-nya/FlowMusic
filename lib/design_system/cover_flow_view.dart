import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../ui/ui.dart';
import '../widgets/plate.dart';

@immutable
class CoverFlowItemData {
  const CoverFlowItemData({
    required this.id,
    required this.title,
    required this.subtitle,
    this.coverUrl,
    this.badge,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? coverUrl;
  final String? badge;
}

/// Velocity-preserving continuous-spring 3D Cover Flow (`SpringScalar` + `StepClock`)
/// with superellipse covers, glossy floor reflection, optical `Plate` play button,
/// mouse-wheel momentum, and haptic detent clicks.
class CoverFlowView extends StatefulWidget {
  const CoverFlowView({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onPlay,
    this.initialIndex = 0,
    this.bottomInset = 72,
    this.onFocusChanged,
  });

  final List<CoverFlowItemData> items;
  final int initialIndex;
  final double bottomInset;
  final ValueChanged<CoverFlowItemData> onOpen;
  final ValueChanged<CoverFlowItemData> onPlay;
  final ValueChanged<int>? onFocusChanged;

  @override
  State<CoverFlowView> createState() => _CoverFlowViewState();
}

class _CoverFlowViewState extends State<CoverFlowView>
    with SingleTickerProviderStateMixin {
  static const double _reflectionRatio = 0.42;
  static const double _sideAngleRad = 62.0 * math.pi / 180.0;
  static const double _sideScale = 0.88;
  static const double _firstGap = 0.62;
  static const double _step = 0.25;
  static const _snapSpring = SpringSpec(165, 0.96);

  late final Ticker _ticker = createTicker(_onTick);
  final _clock = StepClock();
  final _offset = SpringScalar();

  double _target = 0.0;
  bool _dragging = false;
  double _livePosition = 0.0;
  int _lastTickIndex = 0;
  DateTime _lastHapticTime = DateTime.fromMillisecondsSinceEpoch(0);

  double get _presented => _dragging ? _livePosition : (_target + _offset.x);

  @override
  void initState() {
    super.initState();
    final start = widget.items.isEmpty
        ? 0.0
        : widget.initialIndex.clamp(0, widget.items.length - 1).toDouble();
    _target = start;
    _livePosition = start;
    _lastTickIndex = start.round();
  }

  @override
  void didUpdateWidget(covariant CoverFlowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.isEmpty) {
      _ticker.stop();
      _offset.stop();
      _target = 0;
      _livePosition = 0;
      _lastTickIndex = 0;
    } else if (_target > widget.items.length - 1) {
      _target = (widget.items.length - 1).toDouble();
      _livePosition = _target;
      _offset.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _clock.advance(elapsed);
    final moving = _offset.step(dt, _snapSpring, epsilon: 0.002);
    _checkDetentHaptic(_presented);
    if (!moving) {
      _ticker.stop();
    }
    setState(() {});
  }

  void _setTargetWithVelocity(double nextTarget, {double velocity = 0.0}) {
    if (widget.items.isEmpty) return;
    final maxIdx = (widget.items.length - 1).toDouble();
    final clamped = nextTarget.roundToDouble().clamp(0.0, maxIdx);
    final currentPos = _presented;
    _offset.x = currentPos - clamped;
    _offset.v = velocity;
    if (MediaQuery.disableAnimationsOf(context)) {
      _ticker.stop();
      _offset.stop();
      _checkDetentHaptic(clamped);
    }
    _target = clamped;
    _dragging = false;
    if (!_offset.isAtRest) {
      if (!_ticker.isActive) {
        _clock.reset();
        _ticker.start();
      }
    } else {
      setState(() {});
    }
  }

  void _cancelDrag() {
    if (_dragging) _setTargetWithVelocity(_livePosition);
  }

  void _checkDetentHaptic(double pos) {
    if (widget.items.isEmpty) return;
    final idx = pos.round().clamp(0, widget.items.length - 1);
    if ((pos - _lastTickIndex).abs() > 0.54 && idx != _lastTickIndex) {
      _lastTickIndex = idx;
      widget.onFocusChanged?.call(idx);
      final now = DateTime.now();
      if (now.difference(_lastHapticTime).inMilliseconds > 36) {
        _lastHapticTime = now;
        HapticFeedback.selectionClick();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final floorColor = SurfaceLevel.page.colorOf(colorScheme);

    if (widget.items.isEmpty) {
      return ColoredBox(
        color: floorColor,
        child: Center(
          child: Text(
            '暂无可展示的专辑与歌单封面',
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final pos = _presented;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final usableHeight = math.max(
          1.0,
          constraints.maxHeight - widget.bottomInset,
        );
        final labelHeight = MediaQuery.textScalerOf(context).scale(44) + 8;
        final artRoom = math.max(1.0, usableHeight - labelHeight - 16);
        // When the dock leaves a shallow strip of space, the caption
        // slides alongside the artwork. Interpolate all three anchors,
        // including while the dock itself is on its way in.
        final raw = ((labelHeight + 188 - usableHeight) / 85).clamp(0.0, 1.0);
        final beside = raw * raw * (3 - 2 * raw);
        // The bottom inset now includes both floating bars. Reclaim only
        // the extra list spacing, never the area used by the controls.
        final compactHeight = usableHeight + math.min(16.0, widget.bottomInset);
        final stacked = math.min(
          artRoom * .94,
          math.min(340.0, math.min(usableHeight * .60, w * .58)),
        );
        final landscape = math.min(compactHeight * .80, w * .32);
        double between(double a, double b) => a + (b - a) * beside;
        final side = math.max(1.0, between(stacked, landscape));
        final centerX = w * between(.50, .302);
        final centerY = between(
          math.min(
            artRoom - stacked / 2,
            math.max(stacked * .53, usableHeight * .42),
          ),
          compactHeight * .483,
        );
        final labelY = between(
          centerY + side * .5 + 16,
          math.max(0, centerY - labelHeight * .5 + 3),
        );
        final dragStep = side * 0.68;

        final slots =
            ((constraints.maxWidth / 2.0 / side - _firstGap) / _step).ceil() +
            2;
        final reach = math.max(3, math.min(9, slots));
        final centerRounded = pos.round().clamp(0, widget.items.length - 1);
        final startIdx = math.max(0, centerRounded - reach);
        final endIdx = math.min(widget.items.length - 1, centerRounded + reach);

        final indices = <int>[for (int i = startIdx; i <= endIdx; i++) i]
          ..sort((a, b) => (b - pos).abs().compareTo((a - pos).abs()));

        final activeItem = widget.items[centerRounded];

        return Listener(
          onPointerCancel: (_) => _cancelDrag(),
          onPointerSignal: (signal) {
            if (signal is PointerScrollEvent) {
              final delta =
                  signal.scrollDelta.dx.abs() > signal.scrollDelta.dy.abs()
                  ? signal.scrollDelta.dx
                  : signal.scrollDelta.dy;
              final stepDelta = (delta / 90.0).clamp(-3.0, 3.0);
              _setTargetWithVelocity(
                _target + stepDelta.sign,
                velocity: _offset.v + stepDelta * 2.5,
              );
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              _livePosition = _presented;
              _ticker.stop();
              setState(() => _dragging = true);
            },
            onHorizontalDragUpdate: (details) {
              final rawNext = _livePosition - details.delta.dx / dragStep;
              final maxIdx = (widget.items.length - 1).toDouble();
              final bounded = rawNext.clamp(0.0, maxIdx);
              final rubber = bounded + (rawNext - bounded) * 0.28;
              setState(() => _livePosition = rubber);
              _checkDetentHaptic(rubber);
            },
            onHorizontalDragEnd: (details) {
              if (!_dragging) return;
              final velCovers = -(details.primaryVelocity ?? 0.0) / dragStep;
              _setTargetWithVelocity(
                _livePosition + velCovers * 0.20,
                velocity: velCovers.clamp(-18.0, 18.0),
              );
            },
            onHorizontalDragCancel: _cancelDrag,
            child: ColoredBox(
              color: floorColor,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // Subtle ambient radial sheen on the polished floor
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0, -0.15),
                            radius: 0.85,
                            colors: [
                              colorScheme.primary.withValues(
                                alpha: isDark ? 0.12 : 0.07,
                              ),
                              floorColor.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  for (final index in indices)
                    _buildCoverTile(
                      context: context,
                      index: index,
                      pos: pos,
                      item: widget.items[index],
                      side: side,
                      centerX: centerX,
                      centerY: centerY,
                      floorColor: floorColor,
                      isDark: isDark,
                    ),

                  if (beside > 0)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              stops: const [.455, .59, 1],
                              colors: [
                                floorColor.withValues(alpha: 0),
                                floorColor.withValues(alpha: beside),
                                floorColor.withValues(alpha: beside),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    key: const ValueKey('flow-caption'),
                    left: between(32, w * .57),
                    right: between(32, 14),
                    top: labelY,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onOpen(activeItem),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ChangingText(
                            activeItem.title,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: AppTextStyle.headline.of(context),
                          ),
                          const SizedBox(height: 3),
                          ChangingText(
                            activeItem.subtitle,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCoverTile({
    required BuildContext context,
    required int index,
    required double pos,
    required CoverFlowItemData item,
    required double side,
    required double centerX,
    required double centerY,
    required Color floorColor,
    required bool isDark,
  }) {
    final distance = index - pos;
    // The two front projections have to clear each other *before* they
    // swap paint order. The smooth turn keeps the outer stack compact.
    final near = distance.clamp(-1.0, 1.0);
    final turn = math.sin(near * math.pi * .5);
    final spread = math.sin((distance / .70).clamp(-1.0, 1.0) * math.pi * .5);
    final xOffset = (distance * _step + (_firstGap - _step) * spread) * side;
    final scale = 1.0 - turn * turn * (1.0 - _sideScale);
    final angle = -turn * _sideAngleRad;
    final dimming = math.min(
      0.58,
      math.min(1.0, distance.abs()) * 0.18 +
          math.max(0.0, distance.abs() - 1.0) * 0.06,
    );

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, .44 / side)
      ..rotateY(angle)
      ..scaleByDouble(scale, scale, 1.0, 1.0);

    final totalHeight = side * (1.0 + _reflectionRatio) + 2.0;
    final isCentered = distance.abs() < 0.45;

    return Positioned(
      key: ValueKey((index, item.id)),
      left: centerX - side / 2.0 + xOffset,
      top: centerY - side / 2.0,
      width: side,
      height: totalHeight,
      child: Transform(
        alignment: Alignment(0.0, -1.0 + (side / totalHeight)),
        transform: matrix,
        child: GestureDetector(
          onTap: () {
            if ((pos - index).abs() < 0.45) {
              widget.onOpen(item);
            } else {
              _setTargetWithVelocity(index.toDouble());
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: side,
                height: side,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _CoverArtworkFace(coverUrl: item.coverUrl, side: side),
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: AppShape.all(FlowRadius.album),
                          color: floorColor.withValues(alpha: dimming),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: IgnorePointer(
                        ignoring: !isCentered,
                        child: SpringFade(
                          visible: isCentered,
                          child: ElasticPress(
                            child: GestureDetector(
                              onTap: () => widget.onPlay(item),
                              child: Plate(
                                radius: null,
                                padding: EdgeInsets.zero,
                                tintOverride: const Color(0x55181820),
                                child: const SizedBox(
                                  width: 38,
                                  height: 38,
                                  child: Center(
                                    child: GlyphIcon(
                                      MusicGlyphs.play,
                                      size: 18,
                                      color: Color(0xFFFFFFFF),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: side,
                height: side * _reflectionRatio,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.diagonal3Values(1.0, -1.0, 1.0),
                        child: OverflowBox(
                          minHeight: side,
                          maxHeight: side,
                          alignment: Alignment.bottomCenter,
                          child: _CoverArtworkFace(
                            coverUrl: item.coverUrl,
                            side: side,
                          ),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.36, 1.0],
                            colors: [
                              floorColor.withValues(
                                alpha: isDark ? 0.56 : 0.64,
                              ),
                              floorColor.withValues(
                                alpha: isDark ? 0.86 : 0.90,
                              ),
                              floorColor,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverArtworkFace extends StatelessWidget {
  const _CoverArtworkFace({required this.coverUrl, required this.side});

  final String? coverUrl;
  final double side;

  @override
  Widget build(BuildContext context) {
    final url = coverUrl;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(FlowRadius.album),
      child: (url != null && url.isNotEmpty)
          ? MusicArtwork.network(
              url,
              width: side,
              height: side,
              placeholder: _placeholder(context),
            )
          : _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2338), Color(0xFF171824)],
        ),
      ),
      child: Center(
        child: GlyphIcon(
          MusicGlyphs.musicNote,
          size: side * 0.26,
          color: const Color(0x55FFFFFF),
        ),
      ),
    );
  }
}
