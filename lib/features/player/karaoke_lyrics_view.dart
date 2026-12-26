import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/models/lyric_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';

/// 120fps High-Performance Continuous-Physics Karaoke Lyrics Engine:
/// - Virtualized viewport via `SuperSliverList` (zero offscreen widget builds)
/// - Continuous velocity-preserving `SpringValue` line auto-scroll (fast short
///   lines accumulate velocity instead of restarting `ensureVisible` curves)
/// - Active word-synced line rendered via `_KaraokeGlyphPainter` (`CustomPainter`
///   with cached `TextPainter` glyph layout + `repaint: _positionMsNotifier`)
///   for 0-rebuild 120fps syllable sweep, upward float, and long-tone glow
/// - Optical depth blur strictly on nearby visible inactive lines, melting away
///   smoothly on a `SpringValue` when the listener touches to scroll
class KaraokeLyricsView extends ConsumerStatefulWidget {
  const KaraokeLyricsView({
    super.key,
    this.compactAlignment = false,
  });

  final bool compactAlignment;

  @override
  ConsumerState<KaraokeLyricsView> createState() => _KaraokeLyricsViewState();
}

class _KaraokeLyricsViewState extends ConsumerState<KaraokeLyricsView>
    with TickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final ListController _listController = ListController();
  final Map<int, GlobalKey> _lineKeys = {};

  late final Ticker _clockTicker;
  final ValueNotifier<int> _positionMsNotifier = ValueNotifier<int>(0);

  /// Continuous velocity-preserving scroll target spring.
  late final SpringValue _scrollSpring;

  /// 1.0 = full depth-of-field neighbor blur, 0.0 = crisp manual browsing.
  late final SpringValue _blurShare;

  int _activeIndex = -1;
  int _lastTrackLyricsHash = 0;
  bool _userScrolling = false;
  bool _drivingScrollFromSpring = false;
  Timer? _resumeTimer;

  static const _autoScrollSpring = SpringSpec(190, 0.92);

  @override
  void initState() {
    super.initState();
    _scrollSpring = SpringValue(
      vsync: this,
      value: 0,
      spring: _autoScrollSpring,
      epsilon: 0.25,
    )..addListener(_onScrollSpringTick);

    _blurShare = SpringValue(
      vsync: this,
      value: 1.0,
      spring: Springs.fade,
      epsilon: 0.01,
    );

    _clockTicker = createTicker((_) {
      final controller = ref.read(playerControllerProvider.notifier);
      final ms = controller.interpolatedPositionMs();
      if (_positionMsNotifier.value != ms) {
        _positionMsNotifier.value = ms;
      }
      final lyrics = ref.read(playerControllerProvider).lyrics;
      final nextActive = lyrics.activeLineIndex(ms);
      if (nextActive != _activeIndex) {
        final previous = _activeIndex;
        setState(() {
          _activeIndex = nextActive;
        });
        if (!_userScrolling && nextActive >= 0) {
          _targetActiveLine(
            nextActive,
            largeJump: (nextActive - previous).abs() > 8 || previous < 0,
          );
        }
      }
    })..start();
  }

  void _onScrollSpringTick() {
    if (_userScrolling || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final clamped = _scrollSpring.value.clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((pos.pixels - clamped).abs() > 0.2) {
      _drivingScrollFromSpring = true;
      pos.jumpTo(clamped);
      _drivingScrollFromSpring = false;
    }
  }

  void _targetActiveLine(int index, {bool largeJump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolling || !_scrollController.hasClients) return;

      // For an initial seek or large jump where the target row isn't mounted yet,
      // ask SuperSliverList's Fenwick extent tree to bring it into the viewport first.
      var ctx = _lineKeys[index]?.currentContext;
      if (ctx == null && _listController.isAttached) {
        _drivingScrollFromSpring = true;
        _listController.jumpToItem(
          index: index,
          scrollController: _scrollController,
          alignment: 0.34,
        );
        _drivingScrollFromSpring = false;
        _scrollSpring.jumpTo(_scrollController.offset);
        return;
      }

      final renderObj = ctx?.findRenderObject();
      if (renderObj == null) return;
      final viewport = RenderAbstractViewport.maybeOf(renderObj);
      if (viewport == null) return;

      final revealed = viewport.getOffsetToReveal(renderObj, 0.34).offset;
      final pos = _scrollController.position;
      final target = revealed.clamp(pos.minScrollExtent, pos.maxScrollExtent);

      if (largeJump && (target - pos.pixels).abs() > 900) {
        _scrollSpring.jumpTo(target);
        _drivingScrollFromSpring = true;
        pos.jumpTo(target);
        _drivingScrollFromSpring = false;
      } else {
        // Sync spring base if external layout shifted pixels while idle
        if ((_scrollSpring.value - pos.pixels).abs() > 48 &&
            (_scrollSpring.value - _scrollSpring.target).abs() < 1.0) {
          _scrollSpring.jumpTo(pos.pixels);
        }
        _scrollSpring.target = target;
      }
    });
  }

  void _beginUserInteraction() {
    if (!_userScrolling) {
      _userScrolling = true;
      _blurShare.target = 0.0;
    }
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(milliseconds: 2800), () {
      if (!mounted) return;
      _userScrolling = false;
      _blurShare.target = 1.0;
      if (_scrollController.hasClients) {
        _scrollSpring.jumpTo(_scrollController.offset);
      }
      if (_activeIndex >= 0) {
        _targetActiveLine(_activeIndex);
      }
    });
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _clockTicker.dispose();
    _scrollSpring.dispose();
    _blurShare.dispose();
    _positionMsNotifier.dispose();
    _listController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playerControllerProvider);
    final settings = ref.watch(appSettingsProvider);
    final lyrics = playback.lyrics;

    final lyricsHash = identityHashCode(lyrics);
    if (lyricsHash != _lastTrackLyricsHash) {
      _lastTrackLyricsHash = lyricsHash;
      _lineKeys.clear();
      if (_scrollController.hasClients) {
        _scrollSpring.jumpTo(0);
      }
    }

    if (playback.isLoadingLyrics) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ActivityIndicator(
              size: 24,
              color: Color(0xCCFFFFFF),
            ),
            const SizedBox(height: 12),
            Text(
              '正在匹配逐字歌词…',
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: const Color(0xB8FFFFFF)),
            ),
          ],
        ),
      );
    }

    if (lyrics.isInstrumental || lyrics.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const GlyphIcon(
              MusicGlyphs.musicNote,
              size: 38,
              color: Color(0x78FFFFFF),
            ),
            const SizedBox(height: 12),
            Text(
              lyrics.isInstrumental ? '纯音乐，请欣赏' : '暂无同步歌词',
              style: AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: const Color(0xD8FFFFFF)),
            ),
          ],
        ),
      );
    }

    final hPad = widget.compactAlignment ? 20.0 : 30.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _beginUserInteraction(),
      onPointerSignal: (_) => _beginUserInteraction(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (!_drivingScrollFromSpring &&
              notification is ScrollUpdateNotification &&
              notification.dragDetails != null) {
            _beginUserInteraction();
          }
          return false;
        },
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.09, 0.87, 1.0],
            colors: [
              Color(0x00FFFFFF),
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x00FFFFFF),
            ],
          ).createShader(rect),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                sliver: SuperSliverList(
                  listController: _listController,
                  extentEstimation: (index, _) => 76.0,
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      if (index == lyrics.lines.length) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 18, bottom: 150),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: const Color(0x1FFFFFFF),
                                shape: AppShape.full,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                child: Text(
                                  lyrics.contributor != null
                                      ? '${lyrics.source.label} · ${lyrics.contributor}'
                                      : lyrics.source.label,
                                  style: AppTextStyle.caption2
                                      .of(context, emphasized: true)
                                      .copyWith(color: const Color(0x99FFFFFF)),
                                ),
                              ),
                            ),
                          ),
                        );
                      }

                      final line = lyrics.lines[index];
                      final key = _lineKeys.putIfAbsent(index, GlobalKey.new);
                      return _LyricRowItem(
                        key: key,
                        line: line,
                        isActive: index == _activeIndex,
                        distance: _activeIndex < 0
                            ? 0
                            : (index - _activeIndex).abs(),
                        compact: widget.compactAlignment,
                        showTranslation: settings.showTranslation,
                        showRomanization: settings.showRomanization,
                        positionMsListenable: _positionMsNotifier,
                        blurShareListenable: _blurShare,
                        onSeek: () {
                          ref
                              .read(playerControllerProvider.notifier)
                              .seek(Duration(milliseconds: line.startMs));
                        },
                      );
                    },
                    childCount: lyrics.lines.length + 1,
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

class _LyricRowItem extends StatelessWidget {
  const _LyricRowItem({
    super.key,
    required this.line,
    required this.isActive,
    required this.distance,
    required this.compact,
    required this.showTranslation,
    required this.showRomanization,
    required this.positionMsListenable,
    required this.blurShareListenable,
    required this.onSeek,
  });

  final LyricLine line;
  final bool isActive;
  final int distance;
  final bool compact;
  final bool showTranslation;
  final bool showRomanization;
  final ValueListenable<int> positionMsListenable;
  final ValueListenable<double> blurShareListenable;
  final VoidCallback onSeek;

  @override
  Widget build(BuildContext context) {
    final mainFontSize = compact ? 23.5 : 27.0;

    return PressSurface(
      fill: const Color(0x00000000),
      shape: AppShape.all(16),
      inkColor: const Color(0x40FFFFFF),
      onPressed: onSeek,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
        child: SpringBuilder(
          value: isActive ? 1.0 : 0.0,
          spring: Springs.layout,
          builder: (context, activeT, _) {
            final scale = 0.96 + 0.05 * activeT;
            return Transform.scale(
              scale: scale,
              alignment: AlignmentDirectional.centerStart,
              child: ValueListenableBuilder<double>(
                valueListenable: blurShareListenable,
                builder: (context, blurShare, _) {
                  final rawBlur = isActive
                      ? 0.0
                      : (distance <= 5 ? (distance * 0.85).clamp(0.0, 2.8) : 2.6);
                  final sigma = rawBlur * blurShare.clamp(0.0, 1.0);

                  final restAlpha = isActive
                      ? 1.0
                      : (distance == 1
                            ? 0.54
                            : (distance == 2 ? 0.36 : 0.24));
                  final effectiveAlpha = ui.lerpDouble(
                    isActive ? 1.0 : 0.76,
                    restAlpha,
                    blurShare.clamp(0.0, 1.0),
                  )!;

                  Widget column = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showRomanization &&
                          line.romanization != null &&
                          line.romanization!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            line.romanization!,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.2,
                              color: Color(0xFFFFFFFF).withValues(
                                alpha: (effectiveAlpha * 0.74).clamp(0.0, 1.0),
                              ),
                            ),
                          ),
                        ),
                      if (isActive && line.isWordSynced)
                        RepaintBoundary(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final layout = _CachedKaraokeLayout.resolve(
                                line: line,
                                maxWidth: constraints.maxWidth,
                                fontSize: mainFontSize,
                                textScaler: MediaQuery.textScalerOf(context),
                              );
                              return CustomPaint(
                                size: layout.totalSize,
                                painter: _KaraokeGlyphPainter(
                                  layout: layout,
                                  positionMs: positionMsListenable,
                                ),
                              );
                            },
                          ),
                        )
                      else
                        Text(
                          line.text,
                          style: TextStyle(
                            fontSize: mainFontSize,
                            height: 1.32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: const Color(0xFFFFFFFF).withValues(
                              alpha: effectiveAlpha.clamp(0.0, 1.0),
                            ),
                            shadows: isActive
                                ? const [
                                    Shadow(
                                      color: Color(0x55FFFFFF),
                                      blurRadius: 16,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      if (line.backgroundVocal != null &&
                          line.backgroundVocal!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            line.backgroundVocal!,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFFFFFFF).withValues(
                                alpha: (effectiveAlpha * 0.68).clamp(0.0, 1.0),
                              ),
                            ),
                          ),
                        ),
                      if (showTranslation &&
                          line.translation != null &&
                          line.translation!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            line.translation!,
                            style: TextStyle(
                              fontSize: compact ? 15.0 : 16.0,
                              height: 1.34,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFFFFFFF).withValues(
                                alpha: (effectiveAlpha * 0.80).clamp(0.0, 1.0),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );

                  if (sigma > 0.14 && distance <= 5) {
                    column = ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: sigma,
                        sigmaY: sigma,
                      ),
                      child: column,
                    );
                  }
                  return column;
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PlacedWordGlyph {
  const _PlacedWordGlyph({
    required this.word,
    required this.offset,
    required this.size,
    required this.dimPainter,
    required this.litPainter,
  });

  final LyricWord word;
  final Offset offset;
  final Size size;
  final TextPainter dimPainter;
  final TextPainter litPainter;
}

/// Pre-measured word glyph coordinates for an active Karaoke line so 120fps
/// painting performs zero TextPainter.layout calls per frame.
class _CachedKaraokeLayout {
  _CachedKaraokeLayout._({
    required this.key,
    required this.totalSize,
    required this.placedWords,
  });

  final Object key;
  final Size totalSize;
  final List<_PlacedWordGlyph> placedWords;

  static _CachedKaraokeLayout? _last;

  static _CachedKaraokeLayout resolve({
    required LyricLine line,
    required double maxWidth,
    required double fontSize,
    required TextScaler textScaler,
  }) {
    final safeWidth = math.max(60.0, maxWidth);
    final cacheKey = (
      identityHashCode(line),
      safeWidth.round(),
      fontSize,
      textScaler.scale(1.0),
    );
    if (_last != null && _last!.key == cacheKey) {
      return _last!;
    }

    final baseStyle = TextStyle(
      fontSize: fontSize,
      height: 1.34,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.25,
    );
    final dimStyle = baseStyle.copyWith(color: const Color(0x5CFFFFFF));
    final litStyle = baseStyle.copyWith(
      color: const Color(0xFFFFFFFF),
      shadows: const [
        Shadow(color: Color(0x52FFFFFF), blurRadius: 14),
      ],
    );

    final placed = <_PlacedWordGlyph>[];
    double x = 0.0;
    double y = 0.0;
    double rowHeight = fontSize * 1.34;

    for (final word in line.words) {
      final dimTp = TextPainter(
        text: TextSpan(text: word.text, style: dimStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();

      final litTp = TextPainter(
        text: TextSpan(text: word.text, style: litStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();

      final w = litTp.width;
      final h = litTp.height;
      rowHeight = math.max(rowHeight, h);

      if (x > 0 && x + w > safeWidth) {
        x = 0.0;
        y += rowHeight;
      }

      placed.add(
        _PlacedWordGlyph(
          word: word,
          offset: Offset(x, y),
          size: Size(w, h),
          dimPainter: dimTp,
          litPainter: litTp,
        ),
      );
      x += w;
    }

    final built = _CachedKaraokeLayout._(
      key: cacheKey,
      totalSize: Size(safeWidth, y + rowHeight + 4),
      placedWords: placed,
    );
    _last = built;
    return built;
  }
}

class _KaraokeGlyphPainter extends CustomPainter {
  _KaraokeGlyphPainter({
    required this.layout,
    required this.positionMs,
  }) : super(repaint: positionMs);

  final _CachedKaraokeLayout layout;
  final ValueListenable<int> positionMs;

  @override
  void paint(Canvas canvas, Size size) {
    final ms = positionMs.value;

    for (final item in layout.placedWords) {
      final progress = item.word.progressAt(ms);
      final isSinging = progress > 0.0 && progress < 1.0;
      final isLongTone = isSinging && item.word.durationMs >= 700;

      final liftY = progress <= 0.0
          ? 0.0
          : (isSinging ? -2.4 * math.sin(progress * math.pi * 0.65) : -1.3);
      final drawOffset = item.offset.translate(0, liftY);

      if (progress <= 0.0) {
        item.dimPainter.paint(canvas, drawOffset);
        continue;
      }

      if (progress >= 1.0) {
        item.litPainter.paint(canvas, drawOffset);
        continue;
      }

      // Base un-sung layer
      item.dimPainter.paint(canvas, drawOffset);

      // Extra optical bloom behind long sustained notes
      if (isLongTone) {
        final glowCenter =
            drawOffset + Offset(item.size.width * progress, item.size.height / 2);
        canvas.drawCircle(
          glowCenter,
          item.size.height * 0.55,
          Paint()
            ..color = const Color(0x36FFFFFF)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
        );
      }

      // Soft-edge horizontal wipe mask across the active syllable
      final feather = math.min(12.0, item.size.width * 0.28);
      final wipeX = drawOffset.dx + item.size.width * progress;
      final layerRect = (drawOffset & item.size).inflate(8);

      canvas.saveLayer(layerRect, Paint());
      item.litPainter.paint(canvas, drawOffset);
      final maskRect = Rect.fromLTWH(
        drawOffset.dx - 2,
        drawOffset.dy - 6,
        item.size.width + 8,
        item.size.height + 12,
      );
      final leadStop =
          ((wipeX - feather * 0.5 - maskRect.left) / maskRect.width).clamp(
            0.0,
            1.0,
          );
      final trailStop =
          ((wipeX + feather * 0.5 - maskRect.left) / maskRect.width).clamp(
            leadStop,
            1.0,
          );
      canvas.drawRect(
        maskRect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            maskRect.centerLeft,
            maskRect.centerRight,
            const [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
            [leadStop, math.max(leadStop + 0.001, trailStop)],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _KaraokeGlyphPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.positionMs != positionMs;
}
