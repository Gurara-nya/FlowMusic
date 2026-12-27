import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/player/player_layout.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  testWidgets(
    'the two real contours remain concentric while held and released',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bar = find.byKey(const ValueKey('player-surface'));
      final sleeve = find.byKey(const ValueKey('player-sleeve'));
      final clip = find
          .descendant(of: sleeve, matching: find.byType(ClipRSuperellipse))
          .first;
      final glass = find
          .descendant(of: bar, matching: find.byType(LiquidGlass))
          .first;
      void check() {
        final bx = t.getRect(glass);
        final photo = t.getRect(clip);
        final inner = t
            .widget<ClipRSuperellipse>(clip)
            .borderRadius
            .resolve(TextDirection.ltr)
            .topLeft
            .x;
        final outer = t.widget<LiquidGlass>(glass).borderRadius!.topLeft.x;
        final a = bx.width / t.getSize(glass).width;
        final b = photo.width / t.getSize(clip).width;
        expect(photo.left - bx.left, closeTo(photo.top - bx.top, .01));
        expect(photo.left + inner * b, closeTo(bx.left + outer * a, .01));
        expect(photo.top + inner * b, closeTo(bx.top + outer * a, .01));
        expect(
          t.getCenter(find.byKey(const ValueKey('player-caption'))).dy,
          closeTo(photo.center.dy, .01),
        );
      }

      check();
      final old = t.getRect(bar);
      final touch = await t.startGesture(t.getCenter(sleeve));
      for (int i = 0; i < 34; i++) {
        await t.pump(const Duration(microseconds: 8333));
        check();
      }
      expect(t.getRect(bar).width, greaterThan(old.width));
      await touch.cancel();
      for (int i = 0; i < 50; i++) {
        await t.pump(const Duration(microseconds: 8333));
        check();
      }
      await app.state
          .read(appSettingsProvider.notifier)
          .setGlassLook(GlassLook.frosted);
      await app.run(860);
      check();
      await app.close();
    },
  );
  test('the dock uses matching insets at each text scale and width', () {
    for (final width in [288.0, 328.0, 384.0, 450.0, 680.0]) {
      for (var n = 85; n <= 135; n++) {
        final bar = DockLayout(
          Rect.fromLTWH(16, 535, width, DockLayout.heightFor(n / 100)),
        );
        final dx = bar.cover.left - bar.bounds.left,
            dy = bar.cover.top - bar.bounds.top;
        expect(dx, closeTo(dy, .0001));
        expect(bar.bounds.right - bar.button(3).right, closeTo(dx, .0001));
        expect(bar.coverRadius + dx, closeTo(FlowRadius.player, .0001));
        expect(bar.caption.center.dy, closeTo(bar.cover.center.dy, .0001));
        for (int i = 1; i <= 3; i++) {
          expect(bar.button(i).center.dy, closeTo(bar.cover.center.dy, .0001));
        }
      }
    }
  });
}
