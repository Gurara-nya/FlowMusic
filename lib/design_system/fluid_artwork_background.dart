import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'artwork_palette.dart';

/// GPU-accelerated Artwork Fluid Background (`shaders/artwork_flow.frag`).
/// Renders smoothly beneath LiquidGlass panes so the player's optical glass
/// buttons and controls actually refract and disperse the live flowing colors!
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
  static const shaderAsset = 'shaders/artwork_flow.frag';
  static Future<void> prewarm() async {
    await _FluidArtworkBackgroundState.program;
  }

  @override
  State<FluidArtworkBackground> createState() => _FluidArtworkBackgroundState();
}

class _FluidArtworkBackgroundState extends State<FluidArtworkBackground>
    with SingleTickerProviderStateMixin {
  static ui.FragmentProgram? _program;
  static final program = _compileProgram();

  ui.FragmentShader? _shader;
  final _frame = ValueNotifier<int>(0);
  bool _still = false;
  double get _blend =>
      _transitionProgress * _transitionProgress * (3 - 2 * _transitionProgress);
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
    _shader = _program?.fragmentShader();
    final prepared = ArtworkPaletteExtractor.cachedVisual(widget.artworkUrl);
    if (prepared != null) {
      _loadedUrl = widget.artworkUrl;
      _currentTexture = prepared.softenedTexture.clone();
      _colors = _prevColors = prepared.colors;
    } else {
      _loadArtwork(widget.artworkUrl);
    }
    if (_shader == null || _currentTexture == null) _initShaderAndFallback();
    _syncTickerState();
  }

  Future<void> _initShaderAndFallback() async {
    final fallbackTex = await ArtworkPaletteExtractor.fallbackTexture();
    if (mounted && _currentTexture == null) {
      _currentTexture = fallbackTex.clone();
      _frame.value++;
    }

    final loaded = await program;
    if (mounted && loaded != null && _shader == null) {
      _shader = loaded.fragmentShader();
      _frame.value++;
    }
  }

  static Future<ui.FragmentProgram?> _compileProgram() async {
    try {
      return _program = await ui.FragmentProgram.fromAsset(
        FluidArtworkBackground.shaderAsset,
      );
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _ticker.stop();
      _transitionProgress = 1;
    } else {
      _syncTickerState();
    }
  }

  void _syncTickerState() {
    final shouldRun = !_still && (widget.playing || _transitionProgress < 1);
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

    // Hold owned handles so LRU eviction cannot invalidate a visible frame.
    // A rapid A → B → C retarget starts from the current mixture of A and B.
    final old = _previousTexture;
    final current = _currentTexture;
    final mix = _blend;
    if (old != null && current != null && mix < 1) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const target = Rect.fromLTWH(0, 0, 160, 160);
      for (final (image, alpha) in [(old, 1.0), (current, mix)]) {
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          target,
          Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
        );
      }
      final picture = recorder.endRecording();
      _previousTexture = picture.toImageSync(160, 160);
      picture.dispose();
      current.dispose();
    } else {
      _previousTexture = current;
    }
    old?.dispose();
    _currentTexture = prepared.softenedTexture.clone();
    _prevColors = ArtworkColors.lerp(_prevColors, _colors, mix);
    _colors = prepared.colors;
    _transitionProgress = _still || current == null ? 1 : 0;
    _frame.value++;
    _syncTickerState();
  }

  void _onTick(Duration elapsed) {
    if (_lastElapsed == Duration.zero) {
      _lastElapsed = elapsed;
      return;
    }
    final dt = ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(
      0.0,
      0.034,
    );
    _lastElapsed = elapsed;

    if (_transitionProgress < 1.0) {
      _transitionProgress = math.min(1.0, _transitionProgress + dt / 0.65);
    }

    if (widget.playing) {
      final targetEnergy = 0.42 * widget.intensity;
      _energy += (targetEnergy - _energy) * (1.0 - math.exp(-dt / 0.65));

      _flowTime += dt * 1.08 * (1.0 + _energy * 0.52 + _pulse * 0.16);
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
      _energy *= math.exp(-dt / 0.5);
      _pulse *= math.exp(-dt / 0.25);
      _melody *= math.exp(-dt / 0.4);
      _detail *= math.exp(-dt / 0.3);
      bool allSettled = _transitionProgress >= 1.0 && _energy < 0.003;
      for (int i = 0; i < 6; i++) {
        _bands[i] *= math.exp(-dt / 0.32);
        if (_bands[i] >= 0.003) allSettled = false;
      }
      if (allSettled && _ticker.isActive) {
        _ticker.stop();
      }
    }

    _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _shader?.dispose();
    _previousTexture?.dispose();
    _currentTexture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _ArtworkFlowShaderPainter(
        this,
        widget.forceDark ||
            Theme.of(context).colorScheme.brightness == Brightness.dark,
      ),
      size: Size.infinite,
    ),
  );
}

/// The shader and ticker live as long as the surface. A clock tick only
/// invalidates this paint boundary, never the app's layout or widget tree.
class _ArtworkFlowShaderPainter extends CustomPainter {
  _ArtworkFlowShaderPainter(this.source, this.dark)
    : super(repaint: source._frame);
  final _FluidArtworkBackgroundState source;
  final bool dark;
  static const _homes = [
    Offset(.24, .82),
    Offset(.78, .76),
    Offset(.30, .48),
    Offset(.72, .42),
    Offset(.46, .20),
    Offset(.82, .14),
  ];
  static final _outward = _homes
      .map((home) {
        final offset = home - const Offset(.5, .5);
        return offset * (.12 / offset.distance);
      })
      .toList(growable: false);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shader = source._shader;
    final currentTexture = source._currentTexture;
    final previousTexture = source._previousTexture ?? currentTexture;
    final blend = source._blend;
    final time = source._flowTime;
    if (shader == null || currentTexture == null || previousTexture == null) {
      final colors = ArtworkColors.lerp(
        source._prevColors,
        source._colors,
        blend,
      );
      final angle = time * .14;
      final bounds = Offset.zero & size;
      final gradient = LinearGradient(
        begin: Alignment(math.cos(angle), math.sin(angle)),
        end: Alignment(-math.cos(angle), -math.sin(angle)),
        colors: [
          for (final tone in [
            colors.primary,
            colors.tertiary,
            colors.secondary,
            colors.ambient,
          ])
            dark ? Color.lerp(const Color(0xFF121519), tone, .22)! : tone,
        ],
      );
      canvas.drawRect(bounds, Paint()..shader = gradient.createShader(bounds));
      return;
    }
    final darkness = dark ? 1.0 : 0.0;
    final energy = source._energy,
        pulse = source._pulse,
        melody = source._melody,
        detail = source._detail;
    final bands = source._bands;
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

    // These transforms are common to every pixel in a lens. Calculate
    // them once per frame, even if several buttons refract this picture.
    for (int i = 0; i < _homes.length; i++) {
      final p = _homes[i];
      final axis = _outward[i];
      final phase = i * 1.7;
      final angle = time * .05 + i * 1.1;
      final at = 15 + i * 4;
      shader.setFloat(
        at,
        p.dx + math.sin(time * .07 + phase) * .07 + axis.dx * bands[i],
      );
      shader.setFloat(
        at + 1,
        p.dy + math.cos(time * .06 + phase * 1.3) * .07 + axis.dy * bands[i],
      );
      shader.setFloat(at + 2, math.cos(angle));
      shader.setFloat(at + 3, math.sin(angle));
    }
    shader.setImageSampler(0, currentTexture);
    shader.setImageSampler(1, previousTexture);

    // One draw per scene. A second off-screen texture here forces a GPU
    // synchronization point on every drag frame on Android.
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _ArtworkFlowShaderPainter oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.source != source;
}
