import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../core/models/lyric_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import 'lyric_depth.dart';
import 'lyric_ink.dart';

/// Word-synced lyrics driven by the shared playback timeline.
/// - Virtualized viewport via `SuperSliverList` (zero offscreen widget builds)
/// - Continuous velocity-preserving `SpringValue` line auto-scroll (fast short
///   lines accumulate velocity instead of restarting `ensureVisible` curves)
/// - Active word-synced line rendered via `KaraokeLineInk` (`CustomPainter`
///   with cached `TextPainter` glyph layout + `repaint: _positionMsNotifier`)
///   for a paint-only syllable sweep, upward lift and long-tone glow
/// - Optical depth blur strictly on nearby visible inactive lines, melting away
///   smoothly on a `SpringValue` when the listener touches to scroll
class KaraokeLyricsView extends ConsumerStatefulWidget {
  const KaraokeLyricsView({super.key, this.compactAlignment = false});

  final bool compactAlignment;

  @override
  ConsumerState<KaraokeLyricsView> createState() => _KaraokeLyricsViewState();
}

class _KaraokeLyricsViewState extends ConsumerState<KaraokeLyricsView>
    with TickerProviderStateMixin {
  final _scrollController = PullDownController(
    onPull: ExpandingSurface.pullDown,
  );
  final ListController _listController = ListController();
  final Map<int, GlobalKey> _lineKeys = {};

  late final _timeline = ref.read(playerControllerProvider.notifier).timeline;
  bool _listening = false;
  final ValueNotifier<int> _positionMsNotifier = ValueNotifier<int>(0);

  /// Continuous velocity-preserving scroll target spring.
  late final SpringValue _scrollSpring;

  /// 1.0 = full depth-of-field neighbor blur, 0.0 = crisp manual browsing.
  late final SpringValue _blurShare;

  int _activeIndex = -1;
  ParsedLyrics? _lastLyrics;
  bool _needsRefinement = false;
  Size? _lastWindow;
  bool _userScrolling = false;
  final _heldPointers = <int>{};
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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final listen = TickerMode.valuesOf(context).enabled;
    if (listen == _listening) return;
    _listening = listen;
    if (listen) {
      _positionMsNotifier.value = _timeline.value;
      _timeline.addListener(_onTime);
      if (_lastLyrics != null) {
        _activeIndex = _lastLyrics!.activeLineIndex(_timeline.value);
        if (!_userScrolling && _activeIndex >= 0) {
          _targetActiveLine(_activeIndex);
        }
      }
    } else {
      _timeline.removeListener(_onTime);
    }
  }

  void _onTime() {
    final ms = _timeline.value;
    _positionMsNotifier.value = ms;
    final next = _lastLyrics?.activeLineIndex(ms) ?? -1;
    if (next == _activeIndex) return;
    setState(() => _activeIndex = next);
    if (!_userScrolling && next >= 0) _targetActiveLine(next);
  }

  void _onScrollSpringTick() {
    if (_userScrolling || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return;
    final clamped = _scrollSpring.value.clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((pos.pixels - clamped).abs() > 0.2) {
      _drivingScrollFromSpring = true;
      pos.jumpTo(clamped);
      _drivingScrollFromSpring = false;
    }
    if (_needsRefinement && _lineKeys[_activeIndex]?.currentContext != null) {
      _needsRefinement = false;
      _targetActiveLine(_activeIndex);
    }
  }

  void _targetActiveLine(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _userScrolling ||
          !_scrollController.hasClients ||
          index != _activeIndex ||
          index < 0 ||
          index >= (_lastLyrics?.lines.length ?? 0)) {
        return;
      }
      final pos = _scrollController.position;
      if (!pos.hasContentDimensions) return;
      final render = _lineKeys[index]?.currentContext?.findRenderObject();
      final viewport = render == null
          ? null
          : RenderAbstractViewport.maybeOf(render);
      _needsRefinement = viewport == null;
      final revealed = viewport == null
          ? _listController.offsetForItem(index, alignment: .34)
          : viewport.getOffsetToReveal(render!, .34).offset;
      if (revealed == null || !revealed.isFinite) return;
      final target = revealed.clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((_scrollSpring.value - pos.pixels).abs() > 1 &&
          (_scrollSpring.value - _scrollSpring.target).abs() < 1.0) {
        _scrollSpring.jumpTo(pos.pixels);
      }
      _scrollSpring.target = target;
    });
  }

  void _beginUserInteraction() {
    if (!_userScrolling) {
      _userScrolling = true;
      _blurShare.target = 0.0;
    }
    _resumeTimer?.cancel();
    if (_heldPointers.isNotEmpty) return;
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

  void _releasePointer(PointerEvent event) {
    if (_heldPointers.remove(event.pointer)) _beginUserInteraction();
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    if (_listening) _timeline.removeListener(_onTime);
    _scrollSpring.dispose();
    _blurShare.dispose();
    _positionMsNotifier.dispose();
    _listController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SpringSwap(resizes: false, fadeThrough: true, child: _body(context));

  Widget _body(BuildContext context) {
    final (lyrics, loading) = ref.watch(
      playerControllerProvider.select(
        (state) => (state.lyrics, state.isLoadingLyrics),
      ),
    );
    final (translation, romanization) = ref.watch(
      appSettingsProvider.select(
        (settings) => (settings.showTranslation, settings.showRomanization),
      ),
    );
    final window = MediaQuery.sizeOf(context);
    if (!identical(_lastLyrics, lyrics)) {
      _lastLyrics = lyrics;
      _lineKeys.clear();
      _heldPointers.clear();
      _resumeTimer?.cancel();
      _userScrolling = false;
      _blurShare.target = 1;
      _activeIndex = lyrics.activeLineIndex(_timeline.value);
      _lastWindow = null;
    }
    if (_lastWindow != window) {
      _lastWindow = window;
      if (_activeIndex >= 0) _targetActiveLine(_activeIndex);
    }
    if (loading) {
      return Center(
        key: const ValueKey('lyrics-loading'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ActivityIndicator(size: 24, color: Color(0xCCFFFFFF)),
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
      onPointerDown: (event) {
        _heldPointers.add(event.pointer);
        _beginUserInteraction();
      },
      onPointerUp: _releasePointer,
      onPointerCancel: _releasePointer,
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
              SliverLayoutBuilder(
                builder: (context, box) => SliverToBoxAdapter(
                  child: SizedBox(height: box.viewportMainAxisExtent * .27),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                sliver: SuperSliverList(
                  listController: _listController,
                  extentEstimation: (index, _) => index == null ? 0 : 76.0,
                  delegate: SliverChildBuilderDelegate((context, index) {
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
                      showTranslation: translation,
                      showRomanization: romanization,
                      positionMsListenable: _positionMsNotifier,
                      blurShareListenable: _blurShare,
                      onSeek: () {
                        ref
                            .read(playerControllerProvider.notifier)
                            .seek(Duration(milliseconds: line.startMs));
                      },
                    );
                  }, childCount: lyrics.lines.length + 1),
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
    final mainFontSize = compact
        ? 24.0
        : (MediaQuery.sizeOf(context).width * .025).clamp(28.0, 39.0);

    return PressSurface(
      fill: const Color(0x00000000),
      shape: AppShape.all(FlowRadius.row),
      inkColor: const Color(0x40FFFFFF),
      onPressed: onSeek,
      child: SpringBuilder(
        value: isActive ? 1.0 : 0.0,
        spring: Springs.layout,
        builder: (context, activeT, _) {
          final focus = activeT.clamp(0.0, 1.0);
          final scale = 0.928 + 0.072 * activeT;
          return Transform.scale(
            scale: scale,
            alignment: AlignmentDirectional.centerStart,
            child: SpringBuilder(
              value: distance.toDouble().clamp(0, 6),
              spring: Springs.fade,
              builder: (context, rowDistance, _) =>
                  ValueListenableBuilder<double>(
                    valueListenable: blurShareListenable,
                    builder: (context, blurShare, _) {
                      final depth = (rowDistance * .68).clamp(.68, 2.45);
                      final shoulder = (6 - rowDistance).clamp(0.0, 1.0);
                      final sigma =
                          depth *
                          (1 - focus) *
                          shoulder *
                          blurShare.clamp(0.0, 1.0);
                      final rest =
                          .78 -
                          .16 * (rowDistance - 1).clamp(0.0, 1.0) -
                          .14 * (rowDistance - 2).clamp(0.0, 1.0);
                      final rowAlpha = ui.lerpDouble(
                        ui.lerpDouble(.82, rest, blurShare.clamp(0.0, 1.0))!,
                        1,
                        focus,
                      )!;

                      final passive = focus == 0;
                      final effectiveAlpha = passive ? 1.0 : rowAlpha;
                      final column = Column(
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
                                    alpha: (effectiveAlpha * 0.74).clamp(
                                      0.0,
                                      1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (line.isWordSynced)
                            KaraokeLineInk(
                              line: line,
                              fontSize: mainFontSize,
                              positionMs: positionMsListenable,
                              focus: focus,
                              alpha: effectiveAlpha,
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
                                shadows: focus > .001
                                    ? [
                                        Shadow(
                                          color: const Color(0xFFFFFFFF)
                                              .withValues(alpha: focus / 3),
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
                                    alpha: (effectiveAlpha * 0.68).clamp(
                                      0.0,
                                      1.0,
                                    ),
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
                                    alpha: (effectiveAlpha * 0.80).clamp(
                                      0.0,
                                      1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );

                      return LyricDepth(
                        passive: passive,
                        sigma: sigma,
                        alpha: passive ? rowAlpha : 1,
                        identity: (
                          line,
                          mainFontSize,
                          compact,
                          showTranslation,
                          showRomanization,
                          MediaQuery.textScalerOf(context),
                          DefaultTextStyle.of(context).style,
                        ),
                        child: Padding(
                          // Reserve three sigmas horizontally and vertically.
                          // Active glyphs and their halos are never captured.
                          padding: const EdgeInsets.symmetric(
                            vertical: 11,
                            horizontal: 8,
                          ),
                          child: column,
                        ),
                      );
                    },
                  ),
            ),
          );
        },
      ),
    );
  }
}
