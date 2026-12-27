import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Only the sharp, unchanging text of an inactive row is retained. Its
/// distance from the singer and touch-to-focus remain paint-time inputs.
class LyricDepth extends StatefulWidget {
  const LyricDepth({
    super.key,
    required this.passive,
    required this.identity,
    required this.sigma,
    required this.alpha,
    required this.child,
  });
  final bool passive;
  final Object identity;
  final double sigma;
  final double alpha;
  final Widget child;

  static const shaderAsset = 'shaders/lyric_depth.frag';
  static ui.FragmentProgram? _program;
  static Future<void>? _loading;
  static bool get ready => _program != null;
  static Future<void> prewarm() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      _program = await ui.FragmentProgram.fromAsset(shaderAsset);
    } catch (_) {
      // Keep the native Gaussian path if this backend can't load the shader.
    }
  }

  @visibleForTesting
  static int debugSources = 0;

  @override
  State<LyricDepth> createState() => _LyricDepthState();
}

class _LyricDepthState extends State<LyricDepth> {
  final _snapshot = SnapshotController();
  final _painter = _DepthPainter();
  double? _ratio;

  @override
  void initState() {
    super.initState();
    if (!LyricDepth.ready) {
      LyricDepth.prewarm().then((_) {
        if (mounted && LyricDepth.ready) setState(() {});
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (_ratio != ratio) _snapshot.clear();
    _ratio = ratio;
  }

  @override
  void didUpdateWidget(LyricDepth old) {
    super.didUpdateWidget(old);
    if (old.identity != widget.identity) _snapshot.clear();
  }

  @override
  void dispose() {
    _painter.dispose();
    _snapshot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final retain = widget.passive && LyricDepth.ready;
    _snapshot.allowSnapshotting = retain;
    _painter.update(retain, widget.sigma, widget.alpha);
    return SnapshotWidget(
      mode: SnapshotMode.permissive,
      controller: _snapshot,
      painter: _painter,
      autoresize: true,
      child: ImageFiltered(
        enabled: !retain && widget.sigma > .1,
        imageFilter: ui.ImageFilter.blur(
          sigmaX: widget.sigma,
          sigmaY: widget.sigma,
        ),
        child: widget.child,
      ),
    );
  }
}

class _DepthPainter extends SnapshotPainter {
  ui.FragmentShader? _shader;
  ui.Image? _image;
  double _sigma = 0;
  double _alpha = 1;

  void update(bool retain, double sigma, double alpha) {
    if (!retain) _release();
    if (sigma == _sigma && alpha == _alpha) return;
    _sigma = sigma;
    _alpha = alpha;
    notifyListeners();
  }

  void _release() {
    _shader?.dispose();
    _shader = null;
    _image = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    final shader = _shader ??= LyricDepth._program!.fragmentShader();
    if (!identical(image, _image)) {
      _image = image;
      shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
      assert(() {
        LyricDepth.debugSources++;
        return true;
      }());
    }
    shader
      ..setFloat(0, image.width / pixelRatio)
      ..setFloat(1, image.height / pixelRatio)
      ..setFloat(2, _sigma)
      ..setFloat(3, _alpha);
    context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawRect(Offset.zero & size, Paint()..shader = shader)
      ..restore();
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) {
    if (_alpha < 1) {
      context.pushOpacity(offset, (_alpha * 255).round(), painter);
    } else {
      painter(context, offset);
    }
  }

  @override
  bool shouldRepaint(_DepthPainter oldPainter) => oldPainter != this;
}
