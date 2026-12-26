import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import 'artwork_palette.dart';

/// GPU-accelerated Artwork Fluid Background (`shaders/artwork_flow.frag`).
/// Ported from Coda's `NowPlayingFluidBackground.swift`:
/// - Counter-rotating softened cover layers
/// - 6 rhythmic soft lenses that swell & settle smoothly with playback
/// - Crossfade between previous & current cover textures over 650ms
/// - Automatic gradient fallback if FragmentProgram fails to compile
class FluidArtworkBackground extends StatefulWidget {
  const FluidArtworkBackground({
    super.key,
    required this.artworkUrl,
    required this.playing,
    this.forceDark = true,
    this.intensity = 1.0,
  });

  final String? artworkUrl;
  final bool playing;
  final bool forceDark;
  final double intensity;

  @override
  State<FluidArtworkBackground> createState() => _FluidArtworkBackgroundState();
}

class _FluidArtworkBackgroundState extends State<FluidArtworkBackground>
    with SingleTickerProviderStateMixin {
  static Future<ui.FragmentProgram?>? _programFuture;

  ui.FragmentProgram? _program;
  ui.Image? _currentTexture;
  ui.Image? _previousTexture;
  ArtworkColors _colors = ArtworkColors.fallback;
  ArtworkColors _prevColors = ArtworkColors.fallback;

  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  double _flowTime = 0.0;
  double _transitionProgress = 1.0;
  double _energy = 0.0;
  double _pulse = 0.0;
  double _melody = 0.0;
  double _detail = 0.0;
  final List<double> _bands = List<double>.filled(6, 0.0);

  String? _loadedUrl;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _initShaderAndFallback();
    _loadArtwork(widget.artworkUrl);
    _syncTickerState();
  }

  Future<void> _initShaderAndFallback() async {
    final fallbackTex = await ArtworkPaletteExtractor.fallbackTexture();
    if (mounted && _currentTexture == null) {
      setState(() {
        _currentTexture = fallbackTex;
        _previousTexture = fallbackTex;
      });
    }

    _programFuture ??= _compileProgram();
    final program = await _programFuture;
    if (mounted && program != null) {
      setState(() {
        _program = program;
      });
    }
  }

  static Future<ui.FragmentProgram?> _compileProgram() async {
    try {
      return await ui.FragmentProgram.fromAsset('shaders/artwork_flow.frag');
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant FluidArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkUrl != widget.artworkUrl) {
      _loadArtwork(widget.artworkUrl);
    }
    if (oldWidget.playing != widget.playing) {
      _syncTickerState();
    }
  }

  void _syncTickerState() {
    final shouldRun = widget.playing || _transitionProgress < 0.999;
    if (shouldRun && !_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  Future<void> _loadArtwork(String? url) async {
    if (url == _loadedUrl && _currentTexture != null) return;
    _loadedUrl = url;
    final token = ++_requestToken;

    final prepared = await ArtworkPaletteExtractor.resolve(url);
    if (!mounted || token != _requestToken) return;

    setState(() {
      _previousTexture = _currentTexture ?? prepared.softenedTexture;
      _currentTexture = prepared.softenedTexture;
      _prevColors = _colors;
      _colors = prepared.colors;
      _transitionProgress = 0.0;
    });
    _syncTickerState();
  }

  void _onTick(Duration elapsed) {
    if (_lastElapsed == Duration.zero) {
      _lastElapsed = elapsed;
      return;
    }
    final dt = ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(
      0.0,
      0.08,
    );
    _lastElapsed = elapsed;

    // Crossfade progress (650ms smoothstep)
    if (_transitionProgress < 1.0) {
      _transitionProgress = math.min(1.0, _transitionProgress + dt / 0.65);
    }

    // Organic rhythmic envelope driving the 6 soft lenses while playing
    if (widget.playing) {
      final targetEnergy = 0.42 * widget.intensity;
      _energy += (targetEnergy - _energy) * (1.0 - math.exp(-dt / 0.65));

      _flowTime += dt * 1.45 * (1.0 + _energy * 0.52 + _pulse * 0.16);
      final t = _flowTime;

      final beatWave = math.pow(0.5 + 0.5 * math.sin(t * 1.55), 3.0).toDouble();
      final targetPulse = beatWave * 0.55 * widget.intensity;
      _pulse += (targetPulse - _pulse) * (1.0 - math.exp(-dt / 0.10));

      final targetMelody =
          (0.35 + 0.30 * math.sin(t * 0.72 + 1.1)) * widget.intensity;
      _melody += (targetMelody - _melody) * (1.0 - math.exp(-dt / 0.25));

      final targetDetail =
          (0.25 + 0.25 * math.cos(t * 1.15 + 0.4)) * widget.intensity;
      _detail += (targetDetail - _detail) * (1.0 - math.exp(-dt / 0.20));

      for (int i = 0; i < 6; i++) {
        final phase = i * 1.37;
        final speed = 0.68 + i * 0.19;
        final raw =
            (0.34 +
                0.36 * math.sin(t * speed + phase) +
                0.18 * math.cos(t * (speed * 0.63) - phase)) *
            widget.intensity;
        final clamped = raw.clamp(0.0, 0.92);
        final tau = clamped > _bands[i] ? 0.08 : 0.32;
        _bands[i] += (clamped - _bands[i]) * (1.0 - math.exp(-dt / tau));
      }
    } else {
      // Smoothly settle spots to rest when paused while holding flow position
      _energy *= math.exp(-dt / 0.5);
      _pulse *= math.exp(-dt / 0.25);
      _melody *= math.exp(-dt / 0.4);
      _detail *= math.exp(-dt / 0.3);
      bool allSettled = _transitionProgress >= 0.999 && _energy < 0.003;
      for (int i = 0; i < 6; i++) {
        _bands[i] *= math.exp(-dt / 0.32);
        if (_bands[i] >= 0.003) allSettled = false;
      }
      if (allSettled && _ticker.isActive) {
        _ticker.stop();
      }
    }

    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark =
        widget.forceDark || Theme.of(context).brightness == Brightness.dark;
    final blend =
        _transitionProgress *
        _transitionProgress *
        (3.0 - 2.0 * _transitionProgress);

    final program = _program;
    final currTex = _currentTexture;
    final prevTex = _previousTexture ?? currTex;

    if (program != null && currTex != null && prevTex != null) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: _ArtworkFlowShaderPainter(
            program: program,
            currentTexture: currTex,
            previousTexture: prevTex,
            time: _flowTime,
            darkness: isDark ? 1.0 : 0.0,
            blend: blend,
            energy: _energy,
            pulse: _pulse,
            melody: _melody,
            detail: _detail,
            bands: _bands,
          ),
          size: Size.infinite,
        ),
      );
    }

    // Smooth animated multi-gradient fallback
    final activeColors = ArtworkColors.lerp(_prevColors, _colors, blend);
    final angle = _flowTime * 0.14;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(math.cos(angle), math.sin(angle)),
          end: Alignment(-math.cos(angle), -math.sin(angle)),
          colors: [
            activeColors.primary,
            activeColors.tertiary,
            activeColors.secondary,
            activeColors.ambient,
          ],
        ),
      ),
    );
  }
}

class _ArtworkFlowShaderPainter extends CustomPainter {
  _ArtworkFlowShaderPainter({
    required this.program,
    required this.currentTexture,
    required this.previousTexture,
    required this.time,
    required this.darkness,
    required this.blend,
    required this.energy,
    required this.pulse,
    required this.melody,
    required this.detail,
    required this.bands,
  });

  final ui.FragmentProgram program;
  final ui.Image currentTexture;
  final ui.Image previousTexture;
  final double time;
  final double darkness;
  final double blend;
  final double energy;
  final double pulse;
  final double melody;
  final double detail;
  final List<double> bands;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shader = program.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, time);
    shader.setFloat(3, darkness);
    shader.setFloat(4, blend);
    shader.setFloat(5, energy);
    shader.setFloat(6, pulse);
    shader.setFloat(7, melody);
    shader.setFloat(8, detail);
    shader.setFloat(9, bands[0]);
    shader.setFloat(10, bands[1]);
    shader.setFloat(11, bands[2]);
    shader.setFloat(12, bands[3]);
    shader.setFloat(13, bands[4]);
    shader.setFloat(14, bands[5]);

    shader.setImageSampler(0, currentTexture);
    shader.setImageSampler(1, previousTexture);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _ArtworkFlowShaderPainter oldDelegate) {
    return oldDelegate.time != time ||
        oldDelegate.blend != blend ||
        oldDelegate.darkness != darkness ||
        oldDelegate.currentTexture != currentTexture ||
        oldDelegate.previousTexture != previousTexture;
  }
}
