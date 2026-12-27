import 'dart:async';

import 'package:flowmusic/app.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/home/home_page.dart';
import 'package:flowmusic/main.dart' as launch;
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  testWidgets(
    'first scene is usable while the media session is still binding',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final root = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          neteaseClientProvider.overrideWithValue(FakeNeteaseClient()),
          audioEngineEnabledProvider.overrideWithValue(false),
        ],
      );
      addTearDown(root.dispose);
      final bound = Completer<void>();
      var connections = 0;
      launch.startFlowMusic(
        root,
        connect: (actual) {
          connections++;
          expect(actual, same(root));
          return bound.future;
        },
      );
      await t.pump();
      await t.pump();
      expect(find.byType(FlowMusicApp), findsOneWidget);
      expect(find.byType(HomePage), findsOneWidget);
      expect(connections, 1);
      expect(bound.isCompleted, isFalse);
      bound.complete();
      await t.pump();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('player lenses share one scene and use local glass contrast', (
    t,
  ) async {
    final app = await FlowTestApp.open(t, size: FlowTestApp.phone);
    addTearDown(app.close);
    final scene = t.widget<LiquidGlassScope>(
      find.byType(LiquidGlassScope).first,
    );
    expect(scene.enabled, isTrue);
    expect(scene.quality, LiquidGlassQuality.ultra);
    expect(scene.localContrast, isTrue);
    expect(find.byType(LiquidGlass), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(LiquidGlassGroup),
        matching: find.byType(LiquidGlassGroup),
      ),
      findsNothing,
    );
  });
}
