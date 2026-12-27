import 'package:flowmusic/features/player/lyric_depth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('depth changes, touch and refocus keep a single sharp source', (
    t,
  ) async {
    await t.runAsync(LyricDepth.prewarm);
    expect(LyricDepth.ready, isTrue);
    final counter = LyricDepth.debugSources;
    Future<void> show(
      double sigma, {
      bool passive = true,
      String text = 'Test',
      double ratio = 2,
    }) => t.pumpWidget(
      MediaQuery(
        data: MediaQueryData(devicePixelRatio: ratio),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: LyricDepth(
              identity: text,
              passive: passive,
              sigma: sigma,
              alpha: .66,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(text),
              ),
            ),
          ),
        ),
      ),
    );
    await show(2.45);
    for (var i = 0; i <= 30; i++) {
      await show(2.45 - i * 2.45 / 30);
    }
    expect(LyricDepth.debugSources, counter + 1);
    await show(.8, text: 'Next');
    expect(LyricDepth.debugSources, counter + 2);
    await show(.8, text: 'Next', ratio: 3);
    expect(LyricDepth.debugSources, counter + 3);
    await show(.2, passive: false);
    await show(0, passive: false);
    expect(LyricDepth.debugSources, counter + 3);
    await show(.68);
    expect(LyricDepth.debugSources, counter + 4);
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });
}
