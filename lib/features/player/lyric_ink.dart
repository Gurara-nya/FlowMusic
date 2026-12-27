import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/models/lyric_models.dart';

/// The layout is stable across focus changes. Only a singing or receding
/// line owns a texture, and only the painter listens to the audio clock.
class KaraokeLineInk extends StatefulWidget {
  const KaraokeLineInk({
    super.key,
    required this.line,
    required this.fontSize,
    required this.positionMs,
    required this.focus,
    required this.alpha,
  });

  final LyricLine line;
  final double fontSize;
  final ValueListenable<int> positionMs;
  final double focus, alpha;

  @visibleForTesting
  static int debugBakes = 0;
  @visibleForTesting
  static int debugLiveSheets = 0;

  @override
  State<KaraokeLineInk> createState() => _KaraokeLineInkState();
}

class _KaraokeLineInkState extends State<KaraokeLineInk> {
  _CachedKaraokeLayout? _layout;
  double? _scale;
  _SyllableSheet? _sheet;

  @override
  void dispose() {
    _sheet?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LyricBoundary(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final layout = _CachedKaraokeLayout.resolve(
          line: widget.line,
          typography: DefaultTextStyle.of(context).style,
          maxWidth: constraints.maxWidth,
          fontSize: widget.fontSize,
          textScaler: MediaQuery.textScalerOf(context),
        );
        final scale = widget.focus > .001
            ? MediaQuery.devicePixelRatioOf(context)
            : null;
        if (_layout != layout || _scale != scale) {
          _sheet?.dispose();
          _layout = layout;
          _scale = scale;
          _sheet = scale == null ? null : _SyllableSheet.bake(layout, scale);
        }
        return CustomPaint(
          size: layout.totalSize,
          painter: _KaraokeGlyphPainter(
            layout: layout,
            sheet: _sheet,
            positionMs: widget.positionMs,
            focus: widget.focus,
            alpha: widget.alpha,
          ),
        );
      },
    ),
  );
}

/// The glow and lift extend outside the line box, not its layout. Include
/// those pixels when the compositor allocates a retained layer for the line.
class _LyricBoundary extends SingleChildRenderObjectWidget {
  const _LyricBoundary({required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _LyricPaintBox();
}

class _LyricPaintBox extends RenderRepaintBoundary {
  @override
  Rect get paintBounds => super.paintBounds.inflate(32);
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

/// Pre-measured word glyph coordinates for an active Karaoke line so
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

  // Each live row owns one measurement. Off-screen rows do not keep an
  // album alive and a change of active line cannot change the line breaks.
  static final _measurements = Expando<_CachedKaraokeLayout>();

  static _CachedKaraokeLayout resolve({
    required LyricLine line,
    required TextStyle typography,
    required double maxWidth,
    required double fontSize,
    required TextScaler textScaler,
  }) {
    final safeWidth = math.max(60.0, maxWidth);
    final cacheKey = (
      typography.fontFamily,
      typography.fontFamilyFallback,
      typography.locale,
      safeWidth,
      fontSize,
      textScaler.scale(fontSize),
    );
    final prior = _measurements[line];
    if (prior != null && prior.key == cacheKey) return prior;

    final baseStyle = typography.copyWith(
      fontSize: fontSize,
      height: 1.34,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.25,
    );
    final dimStyle = baseStyle.copyWith(color: const Color(0xC4FFFFFF));
    final litStyle = baseStyle.copyWith(
      color: const Color(0xFFFFFFFF),
      shadows: const [],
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
      )..layout(maxWidth: safeWidth);

      final litTp = TextPainter(
        text: TextSpan(text: word.text, style: litStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout(maxWidth: safeWidth);

      final w = litTp.width;
      final h = litTp.height;
      if (x > 0 && x + w > safeWidth) {
        x = 0.0;
        y += rowHeight;
        rowHeight = 0.0;
      }
      rowHeight = math.max(rowHeight, h);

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
    _measurements[line] = built;
    return built;
  }
}

/// One physical-pixel texture for the current line. The words are spaced
/// apart by more than three blur sigmas on both sides, so a single Gaussian
/// pass can paint their independent white shadows. The long-note spotlight
/// has its own slot per height; its position and envelope are still live.
class _SyllableSheet {
  _SyllableSheet._(this.image, this.scale, this.slots, this.spots);

  static const shadow = Shadow(color: Color(0x52FFFFFF), blurRadius: 14);
  static const bleed = 32.0;
  static const _spotSigma = 14.0;
  static const _maxSide = 2048;
  static const _maxPixels = 2 * 1024 * 1024;
  final ui.Image image;
  final double scale;
  final List<Rect> slots;
  final Map<double, Rect> spots;

  static _SyllableSheet? bake(_CachedKaraokeLayout layout, double scale) {
    final words = layout.placedWords;
    if (words.isEmpty || !scale.isFinite || scale <= 0) return null;
    final slots = <Rect>[];
    final spots = <double, Rect>{};
    int width = 0, y = 0, x = 0, rowHeight = 0;
    Rect? allocate(double w, double h) {
      final sw = (scale * w).ceil(), sh = (scale * h).ceil();
      if (sw > _maxSide || sh > _maxSide) return null;
      if (x + sw > _maxSide) {
        y += rowHeight;
        rowHeight = 0;
        x = 0;
      }
      rowHeight = math.max(rowHeight, sh);
      width = math.max(width, x + sw);
      if (y + rowHeight > _maxSide || width * (y + rowHeight) > _maxPixels) {
        return null;
      }
      final r = Rect.fromLTWH(
        x.toDouble(),
        y.toDouble(),
        sw.toDouble(),
        sh.toDouble(),
      );
      x += sw;
      return r;
    }

    for (final glyph in words) {
      final slot = allocate(
        glyph.size.width + bleed * 2,
        glyph.size.height + bleed * 2,
      );
      if (slot == null) return null;
      slots.add(slot);
    }
    for (final glyph in words) {
      final h = glyph.size.height;
      if (glyph.word.durationMs < 700 || spots.containsKey(h)) continue;
      final side = 2 * (h * .55 + 3 * _spotSigma + 2);
      final slot = allocate(side, side);
      if (slot == null) return null;
      spots[h] = slot;
    }

    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(scale);
    void drawLetters() {
      for (var i = 0; i < slots.length; i++) {
        final origin = slots[i].topLeft / scale + const Offset(bleed, bleed);
        words[i].litPainter.paint(canvas, origin);
      }
    }

    final sigma = shadow.blurSigma;
    canvas.saveLayer(
      null,
      Paint()
        ..color = shadow.color
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    );
    drawLetters();
    canvas.restore();
    for (final spot in spots.entries) {
      canvas.drawCircle(
        spot.value.center / scale,
        spot.key * .55,
        Paint()
          ..color = const Color(0xffffffff)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _spotSigma),
      );
    }
    final picture = rec.endRecording();
    try {
      final image = picture.toImageSync(width, y + rowHeight);
      assert(() {
        KaraokeLineInk.debugBakes++;
        KaraokeLineInk.debugLiveSheets++;
        return true;
      }());
      return _SyllableSheet._(image, scale, slots, spots);
    } finally {
      picture.dispose();
    }
  }

  final _ink = Paint()..filterQuality = FilterQuality.low;

  void paint(Canvas canvas, int index, Offset offset) {
    final src = slots[index];
    final dst = (offset - const Offset(bleed, bleed)) & (src.size / scale);
    canvas.drawImageRect(image, src, dst, _ink);
  }

  void light(Canvas canvas, Offset center, double h, double alpha) {
    final src = spots[h]!;
    final dst =
        (center - Offset(src.width, src.height) / (2 * scale)) &
        (src.size / scale);
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.low
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
  }

  void dispose() {
    image.dispose();
    assert(() {
      KaraokeLineInk.debugLiveSheets--;
      return true;
    }());
  }
}

class _KaraokeGlyphPainter extends CustomPainter {
  _KaraokeGlyphPainter({
    required this.layout,
    required this.sheet,
    required this.positionMs,
    required this.focus,
    required this.alpha,
  }) : super(repaint: focus > 0 ? positionMs : null);

  final _CachedKaraokeLayout layout;
  final _SyllableSheet? sheet;

  // Exceptionally long lines can exceed the cache budget. Keep every
  // effect in the direct paint path, without allocating a giant bitmap.
  void _lit(Canvas canvas, int index, Offset offset) {
    final cache = sheet;
    if (cache != null) {
      cache.paint(canvas, index, offset);
      // Render the white face at its actual subpixel position. Only the
      // soft shadow is sampled, so movement never resamples sharp type.
      layout.placedWords[index].litPainter.paint(canvas, offset);
      return;
    }
    final glyph = layout.placedWords[index];
    final sigma = _SyllableSheet.shadow.blurSigma;
    canvas.saveLayer(
      (offset & glyph.size).inflate(_SyllableSheet.bleed),
      Paint()
        ..color = _SyllableSheet.shadow.color
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    );
    glyph.litPainter.paint(canvas, offset);
    canvas.restore();
    glyph.litPainter.paint(canvas, offset);
  }

  final ValueListenable<int> positionMs;
  final double focus, alpha;

  @override
  void paint(Canvas canvas, Size size) {
    if (focus < 1) {
      canvas.saveLayer(
        (Offset.zero & size).inflate(32),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }
    final ms = positionMs.value;
    // Once a line starts receding, its completed syllables must never
    // masquerade as sustained notes. Focus is a visual mix, not time.
    if (focus < 1) {
      for (final item in layout.placedWords) {
        final progress = item.word.progressAt(ms);
        item.dimPainter.paint(
          canvas,
          item.offset.translate(0, _lift(progress)),
        );
      }
      if (focus <= .001) {
        canvas.restore();
        return;
      }
      canvas.saveLayer(
        (Offset.zero & size).inflate(32),
        Paint()..color = Color.fromRGBO(255, 255, 255, focus),
      );
    }
    for (final (i, item) in layout.placedWords.indexed) {
      final progress = item.word.progressAt(ms);
      final drawOffset = item.offset.translate(0, _lift(progress));
      if (progress <= 0.0) {
        if (focus >= 1) item.dimPainter.paint(canvas, drawOffset);
        continue;
      }
      if (progress >= 1.0) {
        _lit(canvas, i, drawOffset);
        continue;
      }
      if (focus >= 1) item.dimPainter.paint(canvas, drawOffset);
      if (item.word.durationMs >= 700) {
        final glowCenter =
            drawOffset +
            Offset(item.size.width * progress, item.size.height / 2);
        final envelope = Curves.easeInOut.transform(
          (math.min(progress, 1 - progress) * 7).clamp(0, 1),
        );
        if (sheet case final cache?) {
          cache.light(canvas, glowCenter, item.size.height, .21 * envelope);
        } else {
          canvas.drawCircle(
            glowCenter,
            item.size.height * .55,
            Paint()
              ..color = Color.fromRGBO(255, 255, 255, .21 * envelope)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
          );
        }
      }
      final feather = math.min(12.0, item.size.width * .28);
      if (feather <= 0) continue;
      final wipe =
          drawOffset.dx - feather + (item.size.width + 2 * feather) * progress;
      final bounds = (drawOffset & item.size).inflate(_SyllableSheet.bleed + 1);
      canvas.saveLayer(bounds, Paint());
      _lit(canvas, i, drawOffset);
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(wipe - feather, 0),
            Offset(wipe + feather, 0),
            const [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
          ),
      );
      canvas.restore();
    }
    if (focus < 1) {
      canvas.restore(); // lit syllables
      canvas.restore(); // entire row
    }
  }

  double _lift(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return -1.3 * focus;
    final wave = math.sin(math.pi * t);
    return -focus * (1.3 * t * t * (3 - 2 * t) + 1.65 * wave * wave);
  }

  @override
  bool shouldRepaint(covariant _KaraokeGlyphPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.sheet != sheet ||
      oldDelegate.positionMs != positionMs ||
      oldDelegate.alpha != alpha ||
      oldDelegate.focus != focus;
}
