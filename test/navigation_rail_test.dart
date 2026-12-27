import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      'vertical navigation keeps its lens, labels and selection on $platform',
      (t) async {
        final app = await FlowTestApp.open(
          t,
          size: const Size(1100, 800),
          platform: platform,
        );
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final rail = find.byKey(const ValueKey('flow-side-rail'));
        final bar = find.descendant(
          of: rail,
          matching: find.byType(FloatingNavigationBar),
        );
        final toggle = find.byKey(const ValueKey('toggle-side-rail'));
        expect(rail, findsOneWidget);
        expect(t.getSize(rail).width, 180);
        final element = t.element(bar);
        await t.tap(toggle);
        await app.run(123);
        final middle = t.getSize(rail).width;
        expect(middle, inExclusiveRange(84, 180));
        await t.tap(toggle);
        await app.run(830);
        expect(t.getSize(rail).width, 180);
        await t.tap(toggle);
        await app.run(870);
        expect(t.getSize(rail).width, 84);
        expect(t.element(bar), same(element));
        for (final item in FlowTab.values) {
          expect(
            find.descendant(of: rail, matching: find.text(item.label)),
            findsWidgets,
          );
        }
        final r = t.getRect(bar);
        final finger = await t.startGesture(Offset(r.center.dx, r.top + 34));
        for (int i = 1; i <= 18; i++) {
          await finger.moveBy(
            Offset(0, (r.height - 72) / 18),
            timeStamp: Duration(milliseconds: i * 36),
          );
          await t.pump(const Duration(milliseconds: 36));
        }
        expect(app.state.read(flowTabProvider), FlowTab.home);
        await finger.up(timeStamp: const Duration(milliseconds: 840));
        await app.run(750);
        expect(app.state.read(flowTabProvider), FlowTab.settings);
        final cancel = await t.startGesture(Offset(r.center.dx, r.bottom - 35));
        await cancel.moveBy(const Offset(0, -135));
        await cancel.cancel();
        await app.run(800);
        expect(app.state.read(flowTabProvider), FlowTab.settings);
        expect(t.element(bar), same(element));
        await app.close();
      },
    );
  }
  testWidgets('a short rail scrolls without choosing a destination', (t) async {
    final app = await FlowTestApp.open(
      t,
      size: const Size(740, 285),
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final rail = find.byKey(const ValueKey('flow-side-rail'));
    expect(rail, findsOneWidget);
    await t.dragFrom(
      t.getTopLeft(rail) + const Offset(41, 175),
      const Offset(0, -98),
    );
    await app.run(700);
    expect(app.state.read(flowTabProvider), FlowTab.home);
    await app.close();
  });
}
