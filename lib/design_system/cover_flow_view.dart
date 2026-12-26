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
    final floorColor = isDark
        ? const Color(0xFF07070A)
        : const Color(0xFFF4F4F8);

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
        final usableHeight = math.max(
          136.0,
          constraints.maxHeight - widget.bottomInset,
        );
        final side = math.min(
          310.0,
          math.max(
            112.0,
            math.min(usableHeight * 0.55, constraints.maxWidth * 0.42),
          ),
        );
        final centerX = constraints.maxWidth / 2.0;
        final centerY = math.max(side * 0.54, usableHeight * 0.42);
        final dragStep = side * 0.42;

        final slots =
            ((constraints.maxWidth / 2.0 / side - _firstGap) / _step).ceil() +
            2;
        final reach = math.max(3, math.min(9, slots));
        final centerRounded = pos.round().clamp(0, widget.items.length - 1);
        final startIdx = math.max(0, centerRounded - reach);
        final endIdx = math.min(widget.items.length - 1, centerRounded + reach);

        final indices = <int>[
          for (int i = startIdx; i <= endIdx; i++) i,
        ]..sort((a, b) => (b - pos).abs().compareTo((a - pos).abs()));

        final activeItem = widget.items[centerRounded];

        return Listener(
          onPointerSignal: (signal) {
            if (signal is PointerScrollEvent) {
              final delta = signal.scrollDelta.dx.abs() >
                      signal.scrollDelta.dy.abs()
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
              final velCovers =
                  -(details.primaryVelocity ?? 0.0) / dragStep;
              _setTargetWithVelocity(
                _livePosition + velCovers * 0.20,
                velocity: velCovers.clamp(-18.0, 18.0),
              );
            },
            onHorizontalDragCancel: () {
              _setTargetWithVelocity(_livePosition);
            },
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

                  // Smooth spring-swapped live centered caption
                  Positioned(
                    left: 32,
                    right: 32,
                    top: centerY + side * 0.5 + 16,
                    child: IgnorePointer(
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
    final near = distance.clamp(-1.0, 1.0);
    final xOffset = (near * _firstGap + (distance - near) * _step) * side;
    final scale = 1.0 - near.abs() * (1.0 - _sideScale);
    final angle = -near * _sideAngleRad;
    final dimming = math.min(
      0.58,
      math.min(1.0, distance.abs()) * 0.18 +
          math.max(0.0, distance.abs() - 1.0) * 0.06,
    );

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0018)
      ..rotateY(angle)
      ..scaleByDouble(scale, scale, 1.0, 1.0);

    final totalHeight = side * (1.0 + _reflectionRatio) + 2.0;
    final isCentered = distance.abs() < 0.45;

    return Positioned(
      key: ValueKey(item.id),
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
                    if (dimming > 0.01)
                      ColoredBox(
                        color: floorColor.withValues(alpha: dimming),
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
                        child: _CoverArtworkFace(
                          coverUrl: item.coverUrl,
                          side: side,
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
      borderRadius: BorderRadius.circular(16),
      child: (url != null && url.isNotEmpty)
          ? Image.network(
              url,
              width: side,
              height: side,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _placeholder(context),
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
