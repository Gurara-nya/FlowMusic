import 'dart:ui' as ui;

import 'package:flowmusic/core/player/playback_timeline.dart';
import 'package:flowmusic/features/player/playback_progress.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (width, height, expanded, textScale) in [
    (264.0, 27.0, 0.0, 1.35),
    (338.0, 27.0, 0.0, 1.0),
    (185.0, 39.0, .45, 1.35),
    (336.0, 52.0, 1.0, 1.0),
    (628.0, 27.0, 0.0, 1.0),
  ]) {
    testWidgets(
      'drawn thumb, semantics and pointer agree at $width × $height, text $textScale',
      (tester) async {
        final timeline = PlaybackTimeline()
          ..reset(const Duration(seconds: 224));
        final key = GlobalKey();
        final seeks = <Duration>[];
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Center(
                child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: PlaybackProgress(
                      timeline: timeline,
                      expanded: expanded,
                      foreground: const Color(0xffffffff),
                      accent: const Color(0xffed8925),
                      trial: false,
                      onSeek: (position) {
                        seeks.add(position);
                        timeline.seek(position);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final node =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final y = ProgressGeometry(Size(width, height), expanded, 30).line.top;
        // The track and the labels have alpha < .8. Find the opaque thumb
        // directly in the painted buffer, without consulting its x geometry.
        Future<int> rightmostPixel(int? second) async {
          if (second != null) {
            timeline.seek(Duration(seconds: second));
            await tester.pump();
          }
          return (await tester.runAsync(() async {
            final image = await node.toImage(pixelRatio: 2);
            try {
              final rgba = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              for (var x = image.width - 1; x >= 0; --x) {
                if (rgba!.getUint8(
                      (image.width * (2 * y).floor() + x) * 4 + 3,
                    ) >=
                    250) {
                  return x;
                }
              }
              return -1;
            } finally {
              image.dispose();
            }
          }))!;
        }

        final a = await rightmostPixel(0);
        final b = await rightmostPixel(224);
        expect(a, greaterThan(0));
        expect(b - a, greaterThan(80), reason: 'start=$a end=$b');
        for (final second in [1, 56, 112, 168, 223]) {
          final point = await rightmostPixel(second);
          expect(point, closeTo(a + (b - a) * second / 224, 1.05));
        }
        final pos = tester.getTopLeft(find.byKey(key)) + Offset(width / 2, y);
        await tester.tapAt(pos);
        await tester.pump();
        expect(seeks, [const Duration(seconds: 112)]);
        // The transport already points at 50%, but a tap arriving from 99%
        // must paint intermediate frames instead of teleporting the marker.
        final mid = (a + b) / 2;
        final first = await rightmostPixel(null);
        expect(first, greaterThan(mid + (b - a) * .20));
        await tester.pump(const Duration(milliseconds: 45));
        final second = await rightmostPixel(null);
        expect(second, inExclusiveRange(mid, first));
        for (int i = 0; i < 22; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(await rightmostPixel(null), closeTo(mid, 1.05));
        final label = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '播放进度',
        );
        expect(
          tester.widget<Semantics>(label).properties.value,
          '01:52 / 03:44',
        );
        tester.widget<Semantics>(label).properties.onIncrease!();
        expect(timeline.value, 117000);
        await tester.pumpWidget(const SizedBox.shrink());
        timeline.dispose();
      },
    );
  }
}
