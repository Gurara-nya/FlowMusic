import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/lyric_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/flow_theme.dart';

/// Apple Music / Coda-inspired synchronized Karaoke Lyrics view:
/// - 60fps interpolated word-by-word soft-edge reveal + glow + gentle lift
/// - Distance-based optical blur & opacity falloff (auto-clears on user touch/scroll)
/// - Inline romanization, translation, and background vocals
/// - Tap any line to seek directly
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
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};

  late final Ticker _clockTicker;
  final ValueNotifier<int> _positionMsNotifier = ValueNotifier<int>(0);

  int _activeIndex = -1;
  bool _userScrolling = false;
  Timer? _resumeAutoScrollTimer;

  @override
  void initState() {
    super.initState();
    _clockTicker = createTicker((_) {
      final controller = ref.read(playerControllerProvider.notifier);
      final ms = controller.interpolatedPositionMs();
      if (_positionMsNotifier.value != ms) {
        _positionMsNotifier.value = ms;
      }
      final lyrics = ref.read(playerControllerProvider).lyrics;
      final nextActive = lyrics.activeLineIndex(ms);
      if (nextActive != _activeIndex) {
        setState(() {
          _activeIndex = nextActive;
        });
        if (!_userScrolling) {
          _scrollToActiveLine();
        }
      }
    });
    _clockTicker.start();
  }

  void _scrollToActiveLine() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _activeIndex < 0) return;
      final key = _lineKeys[_activeIndex];
      final ctx = key?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.34,
          duration: const Duration(milliseconds: 460),
          curve: FlowTheme.fluidCurve,
        );
      }
    });
  }

  void _markUserScrolling() {
    if (!_userScrolling) {
      setState(() {
        _userScrolling = true;
      });
    }
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _userScrolling = false;
        });
        _scrollToActiveLine();
      }
    });
  }

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
    _clockTicker.dispose();
    _positionMsNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playerControllerProvider);
    final settings = ref.watch(appSettingsProvider);
    final lyrics = playback.lyrics;

    if (playback.isLoadingLyrics) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '正在匹配逐字歌词…',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 14,
              ),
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
            Icon(
              Icons.music_note_rounded,
              size: 42,
              color: Colors.white.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 12),
            Text(
              lyrics.isInstrumental ? '纯音乐，请欣赏' : '暂无同步歌词',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.82),
              ),
            ),
          ],
        ),
      );
    }

    // Prune stale keys if track changed
    if (_lineKeys.length > lyrics.lines.length + 10) {
      _lineKeys.clear();
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          _markUserScrolling();
        } else if (notification is ScrollUpdateNotification &&
            notification.dragDetails != null) {
          _markUserScrolling();
        }
        return false;
      },
      child: ShaderMask(
        shaderCallback: (rect) {
          return const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.08, 0.88, 1.0],
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
          ).createShader(rect);
        },
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compactAlignment ? 20 : 28,
            vertical: 110,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < lyrics.lines.length; i++)
                _buildLineItem(
                  index: i,
                  line: lyrics.lines[i],
                  showTranslation: settings.showTranslation,
                  showRomanization: settings.showRomanization,
                ),
              const SizedBox(height: 24),
              // Source attribution pill
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  lyrics.contributor != null
                      ? '${lyrics.source.label} · ${lyrics.contributor}'
                      : lyrics.source.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.58),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLineItem({
    required int index,
    required LyricLine line,
    required bool showTranslation,
    required bool showRomanization,
  }) {
    final key = _lineKeys.putIfAbsent(index, GlobalKey.new);
    final isActive = index == _activeIndex;
    final distance = _activeIndex < 0 ? 0 : (index - _activeIndex).abs();

    final double targetOpacity = _userScrolling
        ? (isActive ? 1.0 : 0.72)
        : (isActive
              ? 1.0
              : (distance == 1
                    ? 0.52
                    : (distance == 2 ? 0.36 : 0.24)));

    final double blurSigma = (_userScrolling || isActive)
        ? 0.0
        : (distance * 0.85).clamp(0.0, 2.8);

    Widget content = Column(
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
                color: Colors.white.withValues(
                  alpha: isActive ? 0.74 : targetOpacity * 0.8,
                ),
              ),
            ),
          ),
        if (isActive && line.isWordSynced)
          ValueListenableBuilder<int>(
            valueListenable: _positionMsNotifier,
            builder: (context, posMs, _) {
              return _WordSyncedKaraokeLine(
                line: line,
                positionMs: posMs,
                fontSize: widget.compactAlignment ? 24 : 27,
              );
            },
          )
        else
          Text(
            line.text,
            style: TextStyle(
              fontSize: widget.compactAlignment ? 23 : 26,
              height: 1.32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: Colors.white.withValues(alpha: targetOpacity),
              shadows: isActive
                  ? [
                      Shadow(
                        color: Colors.white.withValues(alpha: 0.34),
                        blurRadius: 16,
                      ),
                    ]
                  : null,
            ),
          ),
        if (line.backgroundVocal != null && line.backgroundVocal!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              line.backgroundVocal!,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(
                  alpha: isActive ? 0.65 : targetOpacity * 0.75,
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
                fontSize: widget.compactAlignment ? 15 : 16,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(
                  alpha: isActive ? 0.80 : targetOpacity * 0.85,
                ),
              ),
            ),
          ),
      ],
    );

    if (blurSigma > 0.05) {
      content = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: content,
      );
    }

    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: () {
        ref
            .read(playerControllerProvider.notifier)
            .seek(Duration(milliseconds: line.startMs));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 320),
        curve: FlowTheme.fluidCurve,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        transformAlignment: Alignment.centerLeft,
        transform: Matrix4.identity()
          ..scaleByDouble(
            isActive ? 1.02 : 0.96,
            isActive ? 1.02 : 0.96,
            1.0,
            1.0,
          ),
        child: content,
      ),
    );
  }
}

class _WordSyncedKaraokeLine extends StatelessWidget {
  const _WordSyncedKaraokeLine({
    required this.line,
    required this.positionMs,
    required this.fontSize,
  });

  final LyricLine line;
  final int positionMs;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final word in line.words) _buildWordSpan(word),
      ],
    );
  }

  Widget _buildWordSpan(LyricWord word) {
    final progress = word.progressAt(positionMs);
    final isSingingNow = progress > 0.0 && progress < 1.0;
    final isLongTone = word.durationMs >= 750 && isSingingNow;

    // Gentle upward float on sung/active syllables
    final liftY = progress <= 0.0
        ? 0.0
        : (isSingingNow ? -2.2 * progress : -1.2);
    final scale = isLongTone ? 1.0 + 0.045 * (1.0 - (progress - 0.5).abs()) : 1.0;

    final baseStyle = TextStyle(
      fontSize: fontSize,
      height: 1.34,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.25,
    );

    Widget glyph;
    if (progress >= 1.0) {
      glyph = Text(
        word.text,
        style: baseStyle.copyWith(
          color: Colors.white,
          shadows: [
            Shadow(
              color: Colors.white.withValues(alpha: 0.30),
              blurRadius: 12,
            ),
          ],
        ),
      );
    } else if (progress <= 0.0) {
      glyph = Text(
        word.text,
        style: baseStyle.copyWith(
          color: Colors.white.withValues(alpha: 0.36),
        ),
      );
    } else {
      final softLead = (progress - 0.14).clamp(0.0, 1.0);
      final softTrail = (progress + 0.14).clamp(0.0, 1.0);
      glyph = ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) {
          return LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            stops: [softLead, softTrail],
            colors: [
              Colors.white,
              Colors.white.withValues(alpha: 0.36),
            ],
          ).createShader(bounds);
        },
        child: Text(
          word.text,
          style: baseStyle.copyWith(
            color: Colors.white,
            shadows: [
              Shadow(
                color: Colors.white.withValues(
                  alpha: isLongTone ? 0.58 : 0.35,
                ),
                blurRadius: isLongTone ? 18 : 12,
              ),
            ],
          ),
        ),
      );
    }

    return Transform.translate(
      offset: Offset(0, liftY),
      child: Transform.scale(
        scale: scale,
        child: glyph,
      ),
    );
  }
}
