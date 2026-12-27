import 'dart:math' as math;

import 'package:flowmusic/features/player/playback_progress.dart';
import 'package:flowmusic/features/player/player_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dock, playhead, sleeve and transport stay clear across every part of a slow drag', () {
    final warnings = <String, List<String>>{};
    for (final size in [
      const Size(320, 506),
      const Size(360, 578),
      const Size(390, 782),
      const Size(400, 738),
      const Size(430, 824),
      const Size(600, 715),
      const Size(418, 292),
      const Size(452, 296),
      const Size(510, 310),
      const Size(568, 320),
      const Size(700, 353),
      const Size(850, 391),
      const Size(600, 910),
      const Size(768, 1024),
      const Size(800, 1200),
      const Size(1024, 1336),
      const Size(920, 640),
      const Size(1280, 828),
    ]) {
      final width = size.width, height = size.height;
      final wide = PlayerLayout.isWide(size);
      for (final scale in [1.0, 1.35]) {
        for (final docked in width > 600 ? [false] : [true, false]) {
          final barH = DockLayout.heightFor(scale);
          final barW = math.min(680.0, width - (width > 600 ? 110 : 0) - 28);
          final x = width > 600 ? 110 + (width - 110 - barW) * .5 : 14.0;
          final bar = Rect.fromLTWH(
            x,
            height - barH - (docked ? 76 : 8),
            barW,
            barH,
          );
          for (final error in [0.0, 1.0]) {
            for (final panel
                in wide ? [0.0] : [0.0, .25, .50, .69, .75, .82, .91, 1.0]) {
              final layout = PlayerLayout.resolve(
                size: size,
                textScale: scale,
                split: wide ? 1 : 0,
                panel: panel,
                errorShare: error,
              );
              for (var i = 0; i <= 100; i++) {
                final p = PlayerFlight(layout, bar, i * .01);
                final g = ProgressGeometry(
                  p.seek.size,
                  p.during(.39, 1),
                  31 * scale,
                );
                final cy = p.seek.top + g.line.top;
                final stroke = Rect.fromLTRB(
                  p.seek.left,
                  cy - 4,
                  p.seek.right,
                  cy + 4,
                );
                final areas = <String, Rect>{
                  if (p.progress > .83)
                    'back': const Rect.fromLTWH(16, 10, 40, 40),
                  if (p.progress > .83) 'quality': p.quality.deflate(3),
                  'sleeve': p.cover,
                  'caption': p.title.deflate(3),
                  'rail': stroke,
                  'elapsed': Rect.fromLTWH(
                    p.seek.left,
                    p.seek.top + g.textY - 7,
                    g.labelRoom.clamp(0, 33 * scale),
                    14,
                  ),
                  'duration': Rect.fromLTWH(
                    p.seek.right - g.labelRoom.clamp(0, 33 * scale),
                    p.seek.top + g.textY - 7,
                    g.labelRoom.clamp(0, 33 * scale),
                    14,
                  ),
                  for (final k in [1, 2, 3])
                    'button$k': p.button(k).deflate(k == 2 ? 0 : 5),
                };
                void warn(String issue) => (warnings[issue] ??= []).add(
                  '$size text $scale dock $docked panel $panel error $error at $i',
                );
                if (p.title.width < 36) {
                  warn('caption narrower than one character');
                }
                if (g.line.width < 32) warn('rail narrower than 32');
                final seen = <String, Rect>{};
                for (final a in areas.entries) {
                  if (a.value.top < -.01 ||
                      a.value.bottom > height + .01 ||
                      a.value.left < -.01 ||
                      a.value.right > width + .01) {
                    warn('outside ${a.key}');
                  }
                  for (final b in seen.entries) {
                    if (['elapsed', 'duration'].contains(a.key) &&
                        b.key == 'rail') {
                      continue;
                    }
                    if (a.value.overlaps(b.value)) {
                      warn('${a.key} overlaps ${b.key}');
                    }
                  }
                  seen[a.key] = a.value;
                }
              }
            }
          }
        }
      }
    }
    expect(
      warnings.map(
        (key, value) =>
            MapEntry(key, '${value.length} cases, e.g. ${value.first}'),
      ),
      isEmpty,
    );
  });
}
