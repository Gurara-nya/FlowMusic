import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/design_system/cover_flow_view.dart';
import 'package:flowmusic/features/player/playback_progress.dart';
import 'package:flowmusic/ui/ui.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  Future<FlowTestApp> open(WidgetTester t) async {
    final app = await FlowTestApp.open(
      t,
      size: FlowTestApp.phone,
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    return app;
  }

  testWidgets(
    'the front covers clear each other before the stack changes order',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.landscapePhone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final stage = find.byType(CoverFlowView);
      Finder card(int i) =>
          find.byKey(ValueKey((i, samplePlaylists[i].id.toString())));
      final width = t.getSize(card(0)).width;
      final pointer = await t.startGesture(t.getCenter(stage));
      await pointer.moveBy(const Offset(-30, 0));
      await t.pump();
      final nodes = [t.element(card(0)), t.element(card(1))];
      var previous = 0.0;
      for (final pos in [.48, .49, .50, .51, .52, .51, .50, .49]) {
        await pointer.moveBy(Offset(-width * .68 * (pos - previous), 0));
        await t.pump(const Duration(milliseconds: 16));
        double edge(int index, double x) {
          final target = find
              .descendant(
                of: card(index),
                matching: find.byType(GestureDetector),
              )
              .first;
          final box = t.renderObject<RenderBox>(target);
          return box.localToGlobal(Offset(x, width / 2)).dx;
        }

        expect(
          edge(1, 0) - edge(0, width),
          greaterThan(1),
          reason: 'projection gap at $pos',
        );
        expect(t.element(card(0)), same(nodes[0]));
        expect(t.element(card(1)), same(nodes[1]));
        previous = pos;
      }
      await pointer.up();
      await app.run(740);
      await app.close();
    },
  );

  testWidgets(
    'a playlist play button owns its hit area and the sleeve still opens details',
    (t) async {
      final app = await open(t);
      await t.tap(find.byKey(const ValueKey('playlist-play-2001')));
      await app.run(730);
      expect(FlowShell.isStacked(FlowTab.home), isFalse);
      final playback = app.state.read(playerControllerProvider);
      expect(playback.currentTrack, sampleTracks.first);
      expect(playback.queue.length, sampleTracks.length);
      expect(playback.isPlaying, isTrue);
      await t.tap(find.text(samplePlaylists.first.name).first);
      await app.run(750);
      expect(FlowShell.isStacked(FlowTab.home), isTrue);
      await FlowShell.back(FlowTab.home);
      await app.run(750);
      await app.close();
    },
  );

  testWidgets(
    'a system cancellation cannot skip a track or commit an expansion',
    (t) async {
      final app = await open(t);
      final art = find.byKey(const ValueKey('player-sleeve'));
      final mini = t.getRect(art);
      final lift = await t.startGesture(t.getCenter(art));
      await lift.moveBy(const Offset(0, -28));
      await t.pump();
      await lift.moveBy(const Offset(0, -260));
      await t.pump();
      expect(find.byType(NowPlayingPage), findsOneWidget);
      await lift.cancel();
      await app.run(780);
      expect(find.byType(NowPlayingPage), findsNothing);
      expect(t.getRect(art), mini);
      await t.tap(art);
      await app.run(750);
      final current = app.state.read(playerControllerProvider).currentTrack;
      final swipe = await t.startGesture(t.getCenter(art));
      await swipe.moveBy(const Offset(-27, 0));
      await t.pump();
      await swipe.moveBy(const Offset(-135, 0));
      await t.pump();
      await swipe.cancel();
      await t.pump(const Duration(milliseconds: 32));
      final drop = await t.startGesture(t.getCenter(art));
      await drop.moveBy(const Offset(0, 32));
      await t.pump();
      await drop.moveBy(const Offset(0, 300));
      await t.pump();
      await drop.cancel();
      await app.run(800);
      expect(find.byType(NowPlayingPage), findsOneWidget);
      expect(app.state.read(playerControllerProvider).currentTrack, current);
      await app.close();
    },
  );

  testWidgets(
    'the same rail seeks and keeps its exact time through the entire gesture',
    (t) async {
      final app = await open(t);
      final bar = find.byType(PlaybackProgress);
      final state = t.state(bar);
      final clock = app.state.read(playerControllerProvider.notifier).timeline;
      await t.tap(bar);
      await t.pump();
      expect(clock.ratio, closeTo(.5, .001));
      expect(clock.value, 112000);
      final drag = await t.startGesture(
        t.getCenter(find.byKey(const ValueKey('player-sleeve'))),
      );
      for (int i = 0; i < 23; i++) {
        await drag.moveBy(Offset(0, i >= 14 && i <= 18 ? 17 : -22));
        await t.pump(const Duration(milliseconds: 16));
        expect(t.state(bar), same(state));
        expect(bar, findsOneWidget);
        expect(clock.value, 112000);
        expect(t.getSize(bar).width, greaterThan(70));
      }
      await drag.up();
      await app.run(750);
      expect(find.byType(NowPlayingPage), findsOneWidget);
      expect(t.state(bar), same(state));
      final bounds = t.getRect(bar).deflate(6);
      await t.tapAt(Offset(bounds.left + bounds.width * .75, bounds.center.dy));
      await t.pump();
      expect(clock.ratio, closeTo(.75, .003));
      rootNavigatorKey.currentState!.pop();
      await app.run(800);
      expect(t.state(bar), same(state));
      expect(clock.value, closeTo(168000, 4));
      final start = t.getCenter(bar);
      final thumb = await t.startGesture(start);
      await thumb.moveBy(const Offset(-68, 0));
      await t.pump();
      await thumb.moveBy(const Offset(20, 0));
      await t.pump();
      // The drag is a local preview. Commit exactly once on release.
      expect(clock.value, closeTo(168000, 4));
      await thumb.up();
      await app.run(280);
      expect(clock.ratio, inInclusiveRange(.28, .39));
      expect(find.byType(NowPlayingPage), findsNothing);
      final cancelled = await t.startGesture(t.getCenter(bar));
      final before = clock.value;
      await cancelled.moveBy(const Offset(50, 0));
      await t.pump();
      await cancelled.cancel();
      await app.run(180);
      expect(clock.value, before);
      await app.close();
    },
  );

  testWidgets(
    'the mini title and sleeve move together, horizontal swipes commit once and never seek',
    (t) async {
      final app = await open(t);
      final ctrl = app.state.read(playerControllerProvider.notifier);
      await ctrl.playQueue(sampleTracks);
      await ctrl.seek(const Duration(seconds: 50));
      await app.run(650);
      final title = find.byKey(const ValueKey('player-caption'));
      final sleeve = find.descendant(
        of: find.byKey(const ValueKey('player-sleeve')),
        matching: find.byType(MusicArtwork),
      );
      final x = t.getCenter(sleeve).dx;
      for (final cancel in [true, false]) {
        final finger = await t.startGesture(t.getCenter(title));
        for (int i = 0; i < 9; i++) {
          await finger.moveBy(const Offset(-16, 2));
          await app.run(16);
        }
        expect(t.getCenter(sleeve).dx, lessThan(x - 2));
        expect(
          t.getTopLeft(sleeve).dx,
          greaterThanOrEqualTo(
            t.widget<PlaybackSurface>(find.byType(PlaybackSurface)).dock.left,
          ),
        );
        expect(app.state.read(playerControllerProvider).currentIndex, 0);
        if (cancel) {
          await finger.cancel();
        } else {
          await finger.up();
        }
        await app.run(950);
        expect(t.getCenter(sleeve).dx, closeTo(x, .02));
        expect(find.byType(NowPlayingPage), findsNothing);
        expect(
          app.state.read(playerControllerProvider).currentIndex,
          cancel ? 0 : 1,
        );
        if (cancel) {
          expect(
            app.state.read(playerControllerProvider).position.inSeconds,
            50,
          );
        }
      }
      await t.timedDrag(
        sleeve,
        const Offset(148, 0),
        const Duration(milliseconds: 410),
      );
      await app.run(860);
      expect(app.state.read(playerControllerProvider).currentIndex, 0);
      await app.close();
    },
  );

  testWidgets(
    'a popup can be interrupted in flight without compressing the close',
    (t) async {
      final app = await open(t);
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await app.run(960);
      final source = find.text('极高 320k').last;
      final badge = t.element(source);
      await t.tap(source);
      await app.run(196);
      final popup = find.text('标准 · 128k');
      final route = ModalRoute.of(t.element(popup))!;
      expect(route.animation!.value, inInclusiveRange(.24, .35));
      final from = route.animation!.value;
      await t.tapAt(const Offset(28, 461));
      await app.run(168);
      expect(route.animation!.value, inExclusiveRange(.60 * from, .90 * from));
      await app.run(760);
      expect(popup, findsNothing);
      expect(t.element(source), same(badge));
      await app.close();
    },
  );

  testWidgets(
    'transport, lyric panel, tabs and menu remain continuous under repeated input',
    (t) async {
      final app = await open(t);
      final ctrl = app.state.read(playerControllerProvider.notifier);
      final discontinuities = <String>[];
      void check(String name) {
        for (final e in app.jumps) {
          discontinuities.add('$name $e');
        }
        app.forget();
      }

      await ctrl.playQueue(sampleTracks);
      await app.run(800);
      check('load');
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await app.run(760);
      check('expand');
      for (final label in ['歌词', '热评', '队列', '封面']) {
        await t.tap(find.text(label));
        await app.run(750);
        check(label);
      }
      for (final label in ['歌词', '封面', '歌词', '热评', '队列', '封面']) {
        await t.tap(find.text(label));
        await app.run(96);
      }
      await app.run(720);
      check('rapid');
      await t.tap(find.text('极高 320k').last);
      await app.run(680);
      check('menu open');
      expect(find.text('标准 · 128k'), findsOneWidget);
      await t.tapAt(const Offset(60, 385));
      await app.run(680);
      check('menu close');
      expect(find.text('标准 · 128k'), findsNothing);
      await t.tap(find.byKey(const ValueKey('player-button-3')));
      await app.run(790);
      check('next');
      rootNavigatorKey.currentState!.pop();
      await app.run(750);
      check('collapse');
      for (final tab in [
        FlowTab.explore,
        FlowTab.settings,
        FlowTab.library,
        FlowTab.home,
      ]) {
        await app.go(tab, 112);
      }
      await app.run(750);
      check('rapid tabs');
      await app.close();
      expect(discontinuities, isEmpty);
    },
  );
}
