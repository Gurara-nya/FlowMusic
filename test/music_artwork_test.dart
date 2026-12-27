import 'dart:async';
import 'dart:ui' as ui;

import 'package:flowmusic/widgets/music_artwork.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _DelayedCover extends ImageProvider<_DelayedCover> {
  final frame = Completer<ImageInfo>();
  @override
  Future<_DelayedCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _DelayedCover key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(frame.future);

  void ready(int width) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
        .drawPaint(ui.Paint()..color = const ui.Color(0xFF235CAB));
    final pic = recorder.endRecording();
    frame.complete(ImageInfo(image: pic.toImageSync(width, width)));
    pic.dispose();
  }
}

void main() {
  testWidgets(
    'late frames do not blank or replace the latest requested cover',
    (t) async {
      final a = _DelayedCover(),
          b = _DelayedCover(),
          c = _DelayedCover(),
          d = _DelayedCover();
      Future<void> show(_DelayedCover source) => t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: MusicArtwork(image: source, width: 42, height: 42),
            ),
          ),
        ),
      );
      List<int> layers() => t
          .widgetList<RawImage>(find.byType(RawImage))
          .map((item) => item.image!.width)
          .toList();
      await show(a);
      a.ready(10);
      await t.pumpAndSettle();
      expect(layers(), [10]);
      await show(b);
      await t.pump(const Duration(seconds: 4));
      expect(layers(), [10]);
      await show(c);
      b.ready(11);
      await t.pump();
      expect(layers(), [10]);
      c.ready(12);
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(layers(), [10, 12]);
      await show(d);
      d.ready(13);
      for (int i = 0; i < 42; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(layers(), isNotEmpty);
        expect(layers(), isNot(contains(11)));
        expect(layers().length, lessThanOrEqualTo(2));
      }
      expect(layers(), [13]);
      await show(d);
      await t.pump();
      expect(layers(), [13]);
      final bad = _DelayedCover();
      await show(bad);
      bad.frame.completeError(StateError('decoder failed'));
      await t.pump();
      expect(layers(), [13]);
      await t.pumpAndSettle();
      expect(find.byType(ColoredBox), findsOneWidget);
      await show(c);
      await t.pumpAndSettle();
      expect(layers(), [12]);
    },
  );
}
