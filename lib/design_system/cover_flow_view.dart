import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'flow_theme.dart';
import 'glass_surface.dart';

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

/// Classic 3D Cover Flow with glossy floor reflection, drag velocity coasting,
/// mouse-wheel support, and tactile haptic clicks as covers cross center.
/// Ported from Coda's `CoverFlowView.swift`.
class CoverFlowView extends StatefulWidget {
  const CoverFlowView({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onPlay,
    this.initialIndex = 0,
    this.bottomInset = 64,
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

  late final AnimationController _settleController;
  double _position = 0.0;
  double _animFrom = 0.0;
  double _animTo = 0.0;
  int _lastTickIndex = 0;
  DateTime _lastHapticTime = DateTime.fromMillisecondsSinceEpoch(0);
  double? _dragStartPosition;

  @override
  void initState() {
    super.initState();
    _position = widget.items.isEmpty
        ? 0.0
        : widget.initialIndex.clamp(0, widget.items.length - 1).toDouble();
    _lastTickIndex = _position.round();
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..addListener(_onAnimationStep);
  }

  @override
  void didUpdateWidget(covariant CoverFlowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.isEmpty) {
      _position = 0;
      _lastTickIndex = 0;
    } else if (_position > widget.items.length - 1) {
      _position = (widget.items.length - 1).toDouble();
      _lastTickIndex = _position.round();
    }
  }

  void _onAnimationStep() {
    final t = FlowTheme.fluidCurve.transform(_settleController.value);
    final next = _animFrom + (_animTo - _animFrom) * t;
    _updatePosition(next);
  }

  void _updatePosition(double next) {
    setState(() {
      _position = next;
    });
    if (widget.items.isEmpty) return;
    final currentIdx = next.round().clamp(0, widget.items.length - 1);
    if ((next - _lastTickIndex).abs() > 0.54 && currentIdx != _lastTickIndex) {
      _lastTickIndex = currentIdx;
      widget.onFocusChanged?.call(currentIdx);
      final now = DateTime.now();
      if (now.difference(_lastHapticTime).inMilliseconds > 36) {
        _lastHapticTime = now;
        HapticFeedback.selectionClick();
      }
    }
  }

  void _animateToIndex(double targetIndex) {
    if (widget.items.isEmpty) return;
    final maxIdx = (widget.items.length - 1).toDouble();
    final clamped = targetIndex.roundToDouble().clamp(0.0, maxIdx);
    _animFrom = _position;
    _animTo = clamped;
    final distance = (_animTo - _animFrom).abs();
    if (distance < 0.001) {
      _updatePosition(clamped);
      return;
    }
    final ms = (280 + (distance.clamp(0.0, 6.0) * 45)).round();
    _settleController.duration = Duration(milliseconds: ms);
    _settleController.forward(from: 0.0);
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final floorColor = isDark
        ? const Color(0xFF07070A)
        : const Color(0xFFF6F6FA);

    if (widget.items.isEmpty) {
      return ColoredBox(
        color: floorColor,
        child: const Center(child: Text('暂无可浏览的封面')),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final usableHeight = math.max(
          140.0,
          constraints.maxHeight - widget.bottomInset,
        );
        final side = math.min(
          320.0,
          math.max(
            116.0,
            math.min(usableHeight * 0.56, constraints.maxWidth * 0.42),
          ),
        );
        final centerX = constraints.maxWidth / 2.0;
        final centerY = math.max(side * 0.54, usableHeight * 0.43);
        final dragStep = side * 0.42;

        final slots =
            ((constraints.maxWidth / 2.0 / side - _firstGap) / _step).ceil() +
            2;
        final reach = math.max(3, math.min(9, slots));
        final centerRounded = _position.round().clamp(
          0,
          widget.items.length - 1,
        );
        final startIdx = math.max(0, centerRounded - reach);
        final endIdx = math.min(widget.items.length - 1, centerRounded + reach);

        // Paint painter's-algorithm order: farthest covers first, centered cover last on top!
        final indices = <int>[
          for (int i = startIdx; i <= endIdx; i++) i,
        ]..sort((a, b) {
            final da = (a - _position).abs();
            final db = (b - _position).abs();
            return db.compareTo(da);
          });

        final activeItem = widget.items[centerRounded];

        return Listener(
          onPointerSignal: (signal) {
            if (signal is PointerScrollEvent) {
              _settleController.stop();
              final delta = signal.scrollDelta.dx.abs() >
                      signal.scrollDelta.dy.abs()
                  ? signal.scrollDelta.dx
                  : signal.scrollDelta.dy;
              final maxIdx = (widget.items.length - 1).toDouble();
              final next = (_position + delta / 110.0).clamp(0.0, maxIdx);
              _animateToIndex(next);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              _settleController.stop();
              _dragStartPosition = _position;
            },
            onHorizontalDragUpdate: (details) {
              final start = _dragStartPosition ?? _position;
              _dragStartPosition = start;
              final rawNext = _position - details.delta.dx / dragStep;
              final maxIdx = (widget.items.length - 1).toDouble();
              final bounded = rawNext.clamp(0.0, maxIdx);
              final rubber = bounded + (rawNext - bounded) * 0.25;
              _updatePosition(rubber);
            },
            onHorizontalDragEnd: (details) {
              _dragStartPosition = null;
              final velocityCoversPerSec =
                  -(details.primaryVelocity ?? 0.0) / dragStep;
              _animateToIndex(_position + velocityCoversPerSec * 0.22);
            },
            onHorizontalDragCancel: () {
              _dragStartPosition = null;
              _animateToIndex(_position);
            },
            child: ColoredBox(
              color: floorColor,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // Subtle ambient spotlight on the polished floor
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0, -0.15),
                            radius: 0.85,
                            colors: [
                              FlowTheme.accent.withValues(
                                alpha: isDark ? 0.10 : 0.06,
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
                      item: widget.items[index],
                      side: side,
                      centerX: centerX,
                      centerY: centerY,
                      floorColor: floorColor,
                      isDark: isDark,
                    ),

                  // Live centered caption
                  Positioned(
                    left: 32,
                    right: 32,
                    top: centerY + side * 0.5 + 18,
                    child: IgnorePointer(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            activeItem.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            activeItem.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.62)
                                  : Colors.black54,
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
      },
    );
  }

  Widget _buildCoverTile({
    required BuildContext context,
    required int index,
    required CoverFlowItemData item,
    required double side,
    required double centerX,
    required double centerY,
    required Color floorColor,
    required bool isDark,
  }) {
    final distance = index - _position;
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
      left: centerX - side / 2.0 + xOffset,
      top: centerY - side / 2.0,
      width: side,
      height: totalHeight,
      child: Transform(
        alignment: Alignment(0.0, -1.0 + (side / totalHeight)),
        transform: matrix,
        child: GestureDetector(
          onTap: () {
            if ((_position - index).abs() < 0.45) {
              widget.onOpen(item);
            } else {
              _animateToIndex(index.toDouble());
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Main upright cover face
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
                    if (isCentered)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Opacity(
                          opacity: (1.0 - distance.abs() * 2.0).clamp(0.0, 1.0),
                          child: FloatingGlassCircleButton(
                            icon: Icons.play_arrow_rounded,
                            diameter: 38,
                            iconSize: 22,
                            forceDark: true,
                            iconColor: Colors.white,
                            tooltip: '播放',
                            onTap: () => widget.onPlay(item),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              // Glossy inverted floor reflection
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
                            stops: const [0.0, 0.38, 1.0],
                            colors: [
                              floorColor.withValues(alpha: isDark ? 0.58 : 0.65),
                              floorColor.withValues(alpha: isDark ? 0.86 : 0.90),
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
    final radius = BorderRadius.circular(14);
    final url = coverUrl;
    return ClipRRect(
      borderRadius: radius,
      child: (url != null && url.isNotEmpty)
          ? Image.network(
              url,
              width: side,
              height: side,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _placeholder(),
            )
          : _placeholder(),
    );
  }

  Widget _placeholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2338), Color(0xFF171824)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: side * 0.28,
          color: Colors.white.withValues(alpha: 0.32),
        ),
      ),
    );
  }
}
