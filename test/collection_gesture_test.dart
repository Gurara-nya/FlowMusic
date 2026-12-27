import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/features/detail/collection_detail_page.dart';
import 'package:flowmusic/features/home/home_page.dart';
import 'package:flowmusic/widgets/mini_player_dock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  final detail = find.byType(CollectionDetailPage);
  final list = find.byKey(const ValueKey('detail_track_list'));
  final mini = find.byType(PersistentMiniPlayerHost);

  Future<FlowTestApp> open(
    WidgetTester t, {
    bool album = false,
    Size size = FlowTestApp.phone,
  }) async {
    final app = await FlowTestApp.open(
      t,
      size: size,
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    if (album) {
      CollectionDetailPage.openAlbum(
        t.element(find.byType(HomePage)),
        sampleTracks.first.album,
      );
    } else {
      final tile = find.text('深夜光学氛围精选').first;
      await t.ensureVisible(tile);
      await app.run(180);
      await t.tap(tile);
    }
    await app.run(1150);
    expect(FlowShell.isStacked(FlowTab.home), isTrue);
    expect(list, findsOneWidget);
    return app;
  }

  Future<void> move(
    WidgetTester t,
    TestGesture finger,
    double dy,
    int ticks,
  ) async {
    for (int i = 0; i < ticks; i++) {
      await finger.moveBy(Offset(0, dy / ticks));
      await t.pump(FlowTestApp.frame);
    }
    for (int i = 0; i < 8; i++) {
      await t.pump(FlowTestApp.frame);
    }
  }

  for (final album in [false, true]) {
    testWidgets(
      'the list hands a downward pull to its route, cancel and reverse restore it, album=$album',
      (t) async {
        final app = await open(t, album: album);
        final route = ModalRoute.of(t.element(detail))!;
        final bar = t.element(mini);
        final start = Offset(t.getCenter(list).dx, 214);
        for (final cancel in [true, false]) {
          final finger = await t.startGesture(start);
          await move(t, finger, 340, 18);
          final pulled = route.animation!.value;
          expect(pulled, inInclusiveRange(.26, .70));
          expect(route.navigator!.userGestureInProgress, isTrue);
          if (cancel) {
            await finger.cancel();
          } else {
            await move(t, finger, -274, 16);
            expect(route.animation!.value, greaterThan(pulled + .25));
            await finger.up();
          }
          await app.run(1200);
          expect(route.animation!.value, 1);
          expect(detail, findsOneWidget);
          expect(route.navigator!.userGestureInProgress, isFalse);
        }
        final finger = await t.startGesture(start);
        await move(t, finger, 332, 22);
        await finger.up();
        await app.run(1150);
        expect(detail, findsNothing);
        expect(FlowShell.isStacked(FlowTab.home), isFalse);
        expect(t.element(mini), same(bar));
        await app.close();
      },
    );
  }
  testWidgets(
    'a partial return carries the title and the floating sleeve as one card',
    (t) async {
      final app = await open(t);
      final route = ModalRoute.of(t.element(detail))!;
      final label = find
          .descendant(of: list, matching: find.text('深夜光学氛围精选'))
          .first;
      final title = t.getRect(label);
      final finger = await t.startGesture(const Offset(211, 276));
      await move(t, finger, 196, 15);
      final held = t.getRect(label);
      expect(
        held.top - title.top,
        greaterThan(65),
        reason: 'The expanded page must actually follow the finger',
      );
      final flying = find.byKey(const ValueKey('collection-flying-sleeve'));
      expect(flying, findsOneWidget);
      for (int i = 0; i < 28; i++) {
        await finger.moveBy(Offset(0, i < 10 ? 6 : -9));
        await app.run(16);
        if (route.animation!.value > .55) {
          final rect = t.getRect(flying);
          expect(rect.bottom, lessThan(t.getTopLeft(label).dy - 4));
          expect(rect.center.dx, closeTo(t.getCenter(label).dx, 3));
        }
      }
      await finger.cancel();
      await app.run(1160);
      expect(t.getRect(label), title);
      expect(detail, findsOneWidget);
      await app.close();
    },
  );
  testWidgets(
    'reversing through the origin hands the same drag back to the list',
    (t) async {
      final app = await open(t);
      final route = ModalRoute.of(t.element(detail))!;
      final pos = t
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      final finger = await t.startGesture(const Offset(220, 286));
      await move(t, finger, 142, 10);
      expect(route.animation!.value, lessThan(.90));
      await move(t, finger, -232, 16);
      expect(pos.pixels, greaterThan(60));
      await finger.up();
      await app.run(1280);
      expect(route.animation!.value, 1);
      expect(route.navigator!.userGestureInProgress, isFalse);
      expect(pos.pixels, greaterThan(60));
      await app.close();
    },
  );

  testWidgets(
    'downward scroll is consumed by the songs before any pull, even in a single drag',
    (t) async {
      final app = await open(t);
      final route = ModalRoute.of(t.element(detail))!;
      final pos = t
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      expect(pos.maxScrollExtent, greaterThan(108));
      pos.jumpTo(108);
      await app.run(120);
      final finger = await t.startGesture(const Offset(260, 231));
      await move(t, finger, 84, 7);
      expect(pos.pixels, inExclusiveRange(0, 107));
      expect(route.animation!.value, 1);
      await move(t, finger, 168, 12);
      expect(pos.pixels, closeTo(pos.minScrollExtent, .1));
      expect(route.animation!.value, lessThan(.90));
      await finger.up();
      await app.run(1150);
      expect(route.animation!.value, 1);
      expect(pos.pixels, 0);
      await app.close();
    },
  );
}
