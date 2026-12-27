import 'dart:ui' as ui;

import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final axis in Axis.values) {
    testWidgets(
      'lift escapes both viewport edges ($axis) and returns to its cell',
      (t) async {
        final key = GlobalKey();
        final box = GlobalKey();
        var taps = 0;
        await t.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: RepaintBoundary(
                key: key,
                child: Overlay(
                  initialEntries: [
                    OverlayEntry(
                      builder: (_) => Center(
                        child: SizedBox.square(
                          dimension: 120,
                          child: ListView(
                            scrollDirection: axis,
                            padding: EdgeInsets.zero,
                            children: [
                              SizedBox.square(
                                dimension: 120,
                                child: LiftedPress(
                                  child: GestureDetector(
                                    key: box,
                                    onTap: () => taps++,
                                    child: const ColoredBox(
                                      color: Color(0xFF33DD66),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final origin = t.getTopLeft(find.byKey(box));
        final node = box.currentContext;
        Future<List<int>> edges() async {
          return (await t.runAsync(() async {
            final img = await boundary.toImage();
            final data = await img.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            final colors = [
              for (final d in [
                const Offset(-2, 60),
                const Offset(60, -2),
                const Offset(121, 60),
                const Offset(60, 121),
                const Offset(60, 60),
              ])
                data!.getUint8(
                  ((origin.dy + d.dy).round() * img.width +
                              (origin.dx + d.dx).round()) *
                          4 +
                      1,
                ),
            ];
            img.dispose();
            return colors;
          }))!;
        }

        expect(await edges(), [0, 0, 0, 0, 221]);
        final gesture = await t.startGesture(origin + const Offset(60, 60));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump();
        expect(await edges(), [221, 221, 221, 221, 221]);
        expect(box.currentContext, same(node));
        await gesture.up();
        await t.pumpAndSettle();
        expect(await edges(), [0, 0, 0, 0, 221]);
        expect(taps, 1);
      },
    );
  }

  testWidgets(
    'reversing a switch reuses the outgoing node and keeps weights continuous',
    (t) async {
      Widget view(String key) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Center(
            child: SpringSwap(
              resizes: false,
              child: SizedBox(key: ValueKey(key), width: 120, height: 50),
            ),
          ),
        ),
      );
      await t.pumpWidget(view('A'));
      final a = find.byKey(const ValueKey('A'));
      final element = t.element(a);
      await t.pumpWidget(view('B'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      double opacity() => t
          .widget<Fade>(find.ancestor(of: a, matching: find.byType(Fade)))
          .opacity;
      final share = opacity();
      expect(share, inExclusiveRange(0, 1));
      await t.pumpWidget(view('A'));
      expect(t.element(a), same(element));
      expect(opacity(), closeTo(share, .001));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('B')), findsNothing);
    },
  );
}
