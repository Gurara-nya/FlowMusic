import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/features/player/lyric_ink.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

const line = LyricLine(
  text: 'A B C',
  startMs: 0,
  endMs: 3600,
  words: [
    LyricWord(startMs: 0, durationMs: 1200, text: 'A'),
    LyricWord(startMs: 1200, durationMs: 1200, text: 'B'),
    LyricWord(startMs: 2400, durationMs: 1200, text: 'C'),
  ],
);

void main() {
  setUpAll(loadFonts);

  testWidgets('render the glow once, keep live word sweeps and reverse seeks', (
    t,
  ) async {
    final clock = ValueNotifier(0);
    final boundary = GlobalKey();
    addTearDown(clock.dispose);
    Future<void> show({
      double focus = 1,
      double ratio = 2,
      double width = 204,
      LyricLine lyrics = line,
    }) => t.pumpWidget(
      MediaQuery(
        data: MediaQueryData(devicePixelRatio: ratio),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Roboto'),
            child: Center(
              child: RepaintBoundary(
                key: boundary,
                child: Padding(
                  padding: const EdgeInsets.all(36),
                  child: SizedBox(
                    width: width,
                    child: KaraokeLineInk(
                      line: lyrics,
                      fontSize: 28,
                      positionMs: clock,
                      focus: focus,
                      alpha: focus < 1 ? .8 : 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<Uint8List> frame(int time) async {
      clock.value = time;
      await t.pump(const Duration(microseconds: 8333));
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final pixels = await t.runAsync(() async {
        final image = await box.toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          return bytes!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      });
      return pixels!;
    }

    int light(Uint8List p) {
      var sum = 0;
      for (var i = 3; i < p.length; i += 4) {
        sum += p[i];
      }
      return sum;
    }

    final before = KaraokeLineInk.debugBakes;
    await show(focus: 0);
    expect(KaraokeLineInk.debugBakes, before);
    await show();
    final idle = await frame(0);
    final middle = await frame(650);
    final done = await frame(3600);
    expect(light(middle), greaterThan(light(idle)));
    expect(light(done), greaterThan(light(idle)));
    expect(middle, isNot(equals(done)));
    expect(await frame(650), equals(middle));
    for (var i = 0; i < 120; ++i) {
      clock.value = 1500 + (i * 1000 / 120).round();
      await t.pump(const Duration(microseconds: 8333));
    }
    await show(focus: .43);
    expect(KaraokeLineInk.debugBakes, before + 1);
    await show(ratio: 3);
    expect(KaraokeLineInk.debugBakes, before + 2);
    await show(ratio: 3, width: 98);
    expect(KaraokeLineInk.debugBakes, before + 3);
    expect(KaraokeLineInk.debugLiveSheets, 1);
    await show(focus: 0);
    expect(KaraokeLineInk.debugLiveSheets, 0);
    await show();
    await t.pumpWidget(const SizedBox());
    expect(KaraokeLineInk.debugLiveSheets, 0);
  });
}
