import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'unified PlaybackSurface adapts ±15s controls, spoken speed menu, plain-text intro and pauses cleanly on locked VIP episodes',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final ctrl = app.state.read(playerControllerProvider.notifier);
      await ctrl.playQueue(sampleSpokenTracks);
      await ctrl.seek(const Duration(seconds: 40));
      await app.run(800);
      app.forget();

      // Expand the unified PlaybackSurface
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await app.run(820);
      expect(find.byType(NowPlayingPage), findsOneWidget);
      app.expectSmooth('expand spoken PlaybackSurface');

      // 1. Verify ±15s transport slots replace shuffle/repeat smoothly
      expect(find.byKey(const ValueKey('spoken-minus15')), findsOneWidget);
      expect(find.byKey(const ValueKey('spoken-plus15')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('spoken-plus15')));
      await app.run(240);
      expect(ctrl.timeline.position.inSeconds, 55);

      await t.tap(find.byKey(const ValueKey('spoken-minus15')));
      await app.run(240);
      expect(ctrl.timeline.position.inSeconds, inInclusiveRange(40, 41));

      // 2. Verify quality & speed optical menu updates playback rate
      await t.tap(find.text('高清 128k · 1.0x').last);
      await app.run(680);
      expect(find.text('倍速 · 1.5x'), findsOneWidget);
      await t.tap(find.text('倍速 · 1.5x'));
      await app.run(680);
      expect(app.state.read(playerControllerProvider).playbackRate, 1.5);
      expect(ctrl.timeline.rate, 1.5);
      expect(find.text('高清 128k · 1.5x'), findsWidgets);

      // 2b. Verify native sleep timer option in optical capsule menu
      app.forget();
      ctrl.setSleepTimer(stopAfterCurrent: true);
      await app.run(520);
      expect(
        app.state.read(playerControllerProvider).sleepStopAfterCurrent,
        isTrue,
      );
      expect(find.textContaining('播完停'), findsWidgets);
      app.expectSmooth('enable sleep timer badge');
      ctrl.setSleepTimer();
      await app.run(520);
      expect(app.state.read(playerControllerProvider).hasSleepTimer, isFalse);
      app.expectSmooth('disable sleep timer badge');

      // 3. Verify plain-text 简介 panel renders HTML-stripped episode description & tappable timestamp pill
      await t.tap(find.text('简介'));
      await app.run(760);
      expect(find.text('第一集节目简介：探索深空信号。'), findsOneWidget);
      expect(find.text('适合夜间收听。'), findsOneWidget);
      expect(find.text('01:30'), findsOneWidget);
      app.expectSmooth('open plain-text intro panel');

      await t.tap(find.text('01:30'));
      await app.run(240);
      expect(ctrl.timeline.position.inSeconds, 90);

      // 3b. Switch to 热评 panel and verify spring expansion of nested comment replies
      app.forget();
      await t.tap(find.text('热评'));
      await app.run(760);
      app.expectSmooth('switch to spoken comments panel');
      expect(find.text('展开全部 2 条回复'), findsOneWidget);
      app.forget();
      await t.tap(find.text('展开全部 2 条回复'));
      await app.run(680);
      app.expectSmooth('expand nested comment replies');
      expect(find.textContaining('夜航船长：'), findsOneWidget);

      // 4. Verify locked VIP episode (index 2) pauses immediately without runaway auto-skipping
      await ctrl.jumpToIndex(2);
      await app.run(500);
      final lockedState = app.state.read(playerControllerProvider);
      expect(lockedState.currentIndex, 2);
      expect(lockedState.isPlaying, isFalse);
      expect(lockedState.playWhenReady, isFalse);
      expect(lockedState.requiresXimalayaLogin, isTrue);

      await app.close();
    },
  );
}
