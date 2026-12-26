import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

/// Dominant palette & softened GPU texture extracted from an album cover.
/// Uses saturation-weighted circular HSB mean so grey/black borders never wash
/// out vivid cover tones.
@immutable
class ArtworkColors {
  const ArtworkColors({
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.ambient,
  });

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color ambient;

  int get seedArgb => primary.toARGB32();

  static const ArtworkColors fallback = ArtworkColors(
    primary: Color(0xFFEC4949),
    secondary: Color(0xFF1A1828),
    tertiary: Color(0xFF6A2A42),
    ambient: Color(0xFF10131D),
  );

  static ArtworkColors lerp(ArtworkColors a, ArtworkColors b, double t) {
    return ArtworkColors(
      primary: Color.lerp(a.primary, b.primary, t) ?? b.primary,
      secondary: Color.lerp(a.secondary, b.secondary, t) ?? b.secondary,
      tertiary: Color.lerp(a.tertiary, b.tertiary, t) ?? b.tertiary,
      ambient: Color.lerp(a.ambient, b.ambient, t) ?? b.ambient,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtworkColors &&
          primary == other.primary &&
          secondary == other.secondary &&
          tertiary == other.tertiary &&
          ambient == other.ambient;

  @override
  int get hashCode => Object.hash(primary, secondary, tertiary, ambient);
}

class PreparedArtworkVisual {
  const PreparedArtworkVisual({
    required this.colors,
    required this.softenedTexture,
  });

  final ArtworkColors colors;
  final ui.Image softenedTexture;
}

class ArtworkPaletteExtractor {
  ArtworkPaletteExtractor._();

  static final LinkedHashMap<String, ArtworkColors> _colorCache =
      LinkedHashMap<String, ArtworkColors>();
  static final LinkedHashMap<String, ui.Image> _textureCache =
      LinkedHashMap<String, ui.Image>();
  static final Map<String, Future<PreparedArtworkVisual>> _inFlight = {};

  static ui.Image? _fallbackTexture;

  static Future<ui.Image> makePaletteTexture(ArtworkColors colors) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..isAntiAlias = false;
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1, 1),
      paint..color = colors.primary,
    );
    canvas.drawRect(
      const Rect.fromLTWH(1, 0, 1, 1),
      paint..color = colors.tertiary,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 1, 1, 1),
      paint..color = colors.secondary,
    );
    canvas.drawRect(
      const Rect.fromLTWH(1, 1, 1, 1),
      paint..color = colors.ambient,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(2, 2);
    picture.dispose();
    return image;
  }

  static Future<ui.Image> fallbackTexture() async {
    if (_fallbackTexture != null) return _fallbackTexture!;
    _fallbackTexture = await makePaletteTexture(ArtworkColors.fallback);
    return _fallbackTexture!;
  }

  static ArtworkColors? cachedColors(String? url) {
    if (url == null || url.isEmpty) return null;
    return _colorCache[_resizedCoverUrl(url, 320)];
  }

  static Future<PreparedArtworkVisual> resolve(String? imageUrl) async {
    if (imageUrl == null || imageUrl.trim().isEmpty) {
      return PreparedArtworkVisual(
        colors: ArtworkColors.fallback,
        softenedTexture: await fallbackTexture(),
      );
    }

    final normalizedUrl = _resizedCoverUrl(imageUrl, 320);
    final hitColors = _colorCache[normalizedUrl];
    final hitTexture = _textureCache[normalizedUrl];
    if (hitColors != null && hitTexture != null) {
      return PreparedArtworkVisual(
        colors: hitColors,
        softenedTexture: hitTexture,
      );
    }

    final existing = _inFlight[normalizedUrl];
    if (existing != null) return existing;

    final future = _computeFromNetwork(normalizedUrl);
    _inFlight[normalizedUrl] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(normalizedUrl);
    }
  }

  static String _resizedCoverUrl(String raw, int size) {
    final httpsUrl = raw.startsWith('http://')
        ? 'https://${raw.substring(7)}'
        : raw;
    if (httpsUrl.contains('126.net') && !httpsUrl.contains('param=')) {
      final joiner = httpsUrl.contains('?') ? '&' : '?';
      return '$httpsUrl${joiner}param=${size}y$size';
    }
    return httpsUrl;
  }

  static Future<PreparedArtworkVisual> _computeFromNetwork(String url) async {
    try {
      final resp = await http
          .get(
            Uri.parse(url),
            headers: const {'User-Agent': 'Mozilla/5.0 FlowMusic/1.1'},
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return PreparedArtworkVisual(
          colors: ArtworkColors.fallback,
          softenedTexture: await fallbackTexture(),
        );
      }

      final sampleCodec = await ui.instantiateImageCodec(
        resp.bodyBytes,
        targetWidth: 12,
        targetHeight: 12,
      );
      final sampleFrame = await sampleCodec.getNextFrame();
      final sampleBytes = await sampleFrame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      sampleFrame.image.dispose();

      final colors = sampleBytes != null
          ? _extractColorsFromRgba(sampleBytes.buffer.asUint8List())
          : ArtworkColors.fallback;

      final texCodec = await ui.instantiateImageCodec(
        resp.bodyBytes,
        targetWidth: 192,
        targetHeight: 192,
      );
      final texFrame = await texCodec.getNextFrame();
      final softened = await _softenImage(texFrame.image, 160, 160);
      texFrame.image.dispose();

      _putColorCache(url, colors);
      _putTextureCache(url, softened);

      return PreparedArtworkVisual(colors: colors, softenedTexture: softened);
    } catch (_) {
      return PreparedArtworkVisual(
        colors: ArtworkColors.fallback,
        softenedTexture: await fallbackTexture(),
      );
    }
  }

  static Future<ui.Image> _softenImage(
    ui.Image src,
    int width,
    int height,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final dstRect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final srcRect = Rect.fromLTWH(
      0,
      0,
      src.width.toDouble(),
      src.height.toDouble(),
    );

    canvas.drawImageRect(src, srcRect, dstRect.inflate(18), Paint());
    final blurPaint = Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: 11,
        sigmaY: 11,
        tileMode: TileMode.clamp,
      );
    canvas.drawImageRect(src, srcRect, dstRect, blurPaint);

    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }

  static ArtworkColors _extractColorsFromRgba(Uint8List rawData) {
    double sinSum = 0;
    double cosSum = 0;
    double satSum = 0;
    double brightSum = 0;
    double weightSum = 0;

    double secondHueSin = 0;
    double secondHueCos = 0;
    double secondWeight = 0;

    final totalPixels = rawData.length ~/ 4;
    for (int i = 0; i < totalPixels; i++) {
      final offset = i * 4;
      final r = rawData[offset] / 255.0;
      final g = rawData[offset + 1] / 255.0;
      final bVal = rawData[offset + 2] / 255.0;
      final a = rawData[offset + 3] / 255.0;
      if (a < 0.1) continue;

      final maxC = math.max(r, math.max(g, bVal));
      final minC = math.min(r, math.min(g, bVal));
      final delta = maxC - minC;

      double h = 0;
      final double s = maxC == 0 ? 0 : delta / maxC;
      final double v = maxC;

      if (delta > 0.00001) {
        if (r == maxC) {
          h = (g - bVal) / delta;
        } else if (g == maxC) {
          h = 2.0 + (bVal - r) / delta;
        } else {
          h = 4.0 + (r - g) / delta;
        }
        h /= 6.0;
        if (h < 0) h += 1.0;
      }

      final weight = math.max(0.01, s * (1.0 - (v - 0.55).abs()));
      final angle = h * 2.0 * math.pi;
      sinSum += math.sin(angle) * weight;
      cosSum += math.cos(angle) * weight;
      satSum += s * weight;
      brightSum += v * weight;
      weightSum += weight;

      if (i.isOdd) {
        secondHueSin += math.sin(angle) * weight;
        secondHueCos += math.cos(angle) * weight;
        secondWeight += weight;
      }
    }

    if (weightSum <= 0.0001) return ArtworkColors.fallback;

    double hue = math.atan2(sinSum, cosSum) / (2.0 * math.pi);
    if (hue < 0) hue += 1.0;

    double hue2 = secondWeight > 0.001
        ? math.atan2(secondHueSin, secondHueCos) / (2.0 * math.pi)
        : hue + 0.08;
    if (hue2 < 0) hue2 += 1.0;

    final sat = math.min((satSum / weightSum) * 1.22, 0.78);
    final bright = brightSum / weightSum;

    final primary = HSVColor.fromAHSV(
      1.0,
      (hue * 360.0) % 360.0,
      sat.clamp(0.28, 0.82),
      bright.clamp(0.42, 0.68),
    ).toColor();

    final secondary = HSVColor.fromAHSV(
      1.0,
      ((hue + 0.06) * 360.0) % 360.0,
      math.min(sat * 1.1, 0.82),
      (bright * 0.52).clamp(0.13, 0.28),
    ).toColor();

    final tertiary = HSVColor.fromAHSV(
      1.0,
      ((hue2 + 0.04) * 360.0) % 360.0,
      math.min(sat * 1.12, 0.84),
      (bright * 0.88).clamp(0.30, 0.62),
    ).toColor();

    final ambient = HSVColor.fromAHSV(
      1.0,
      ((hue - 0.05 + 1.0) * 360.0) % 360.0,
      math.min(sat * 0.9, 0.70),
      (bright * 0.35).clamp(0.08, 0.18),
    ).toColor();

    return ArtworkColors(
      primary: primary,
      secondary: secondary,
      tertiary: tertiary,
      ambient: ambient,
    );
  }

  static void _putColorCache(String key, ArtworkColors value) {
    _colorCache.remove(key);
    _colorCache[key] = value;
    while (_colorCache.length > 160) {
      _colorCache.remove(_colorCache.keys.first);
    }
  }

  static void _putTextureCache(String key, ui.Image image) {
    _textureCache.remove(key);
    _textureCache[key] = image;
    while (_textureCache.length > 18) {
      final oldestKey = _textureCache.keys.first;
      _textureCache.remove(oldestKey);
    }
  }
}
