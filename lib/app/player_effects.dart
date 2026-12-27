import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' show LiquidGlass, PressSparkles;

import '../design_system/artwork_palette.dart';
import '../design_system/fluid_artwork_background.dart';
import '../features/player/lyric_depth.dart';

/// Load the assets in parallel with settings. Impeller may still need a
/// driver pipeline the first time a fragment program is actually painted.
void preparePlayerEffects() {
  LiquidGlass.prewarm();
  PressSparkles.prewarm();
  unawaited(FluidArtworkBackground.prewarm());
  unawaited(LyricDepth.prewarm());
  if (defaultTargetPlatform == TargetPlatform.android &&
      ui.ImageFilter.isShaderFilterSupported) {
    unawaited(_primeWhileIdle());
  }
}

Future<void> _primeWhileIdle() async {
  final binding = WidgetsBinding.instance;
  await binding.waitUntilFirstFrameRasterized;
  // Queue the two draws separately. Idle priority yields to scrolling,
  // transitions, frame callbacks and the first visible scene.
  for (final (asset, samplers) in [
    (FluidArtworkBackground.shaderAsset, 2),
    (LyricDepth.shaderAsset, 1),
  ]) {
    await binding.scheduleTask<void>(
      () async {
        if (binding.lifecycleState != AppLifecycleState.resumed) return;
        try {
          final program = await ui.FragmentProgram.fromAsset(asset);
          final texture = await ArtworkPaletteExtractor.fallbackTexture();
          final shader = program.fragmentShader();
          try {
            shader
              ..setFloat(0, 8)
              ..setFloat(1, 8)
              ..setFloat(2, 1)
              ..setFloat(3, 1);
            if (samplers == 2) shader.setFloat(4, 1);
            for (int i = 0; i < samplers; ++i) {
              shader.setImageSampler(
                i,
                texture,
                filterQuality: ui.FilterQuality.low,
              );
            }
            final recorder = ui.PictureRecorder();
            ui.Canvas(recorder).drawRect(
              const ui.Rect.fromLTWH(0, 0, 8, 8),
              ui.Paint()..shader = shader,
            );
            final picture = recorder.endRecording();
            try {
              (await picture.toImage(8, 8)).dispose();
            } finally {
              picture.dispose();
            }
          } finally {
            shader.dispose();
          }
        } catch (_) {
          // The live painters already handle unavailable shader backends.
        }
      },
      Priority.idle,
      debugLabel: 'prime $asset',
    );
  }
}
