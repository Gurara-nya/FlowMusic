import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/ui/ui.dart' show rootNavigatorKey;
import 'package:flowmusic/features/home/home_page.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/features/player/karaoke_lyrics_view.dart';
import 'package:flowmusic/features/player/player_layout.dart';
import 'package:flowmusic/features/player/playback_progress.dart';
import 'package:flowmusic/ui/motion/expanding_surface.dart';
import 'package:flowmusic/widgets/mini_player_dock.dart';
import 'package:flowmusic/widgets/music_artwork.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  testWidgets(
    'empty launch has no orphan overlay and first playback survives the keyboard',
    (t) async {
      final app = await FlowTestApp.open(t, withInitialTrack: false);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      expect(find.byType(ExpandingSurface, skipOffstage: false), findsNothing);
      final host = t.element(find.byType(PersistentMiniPlayerHost));
      await app.state
          .read(playerControllerProvider.notifier)
          .playQueue(sampleTracks);
      await app.run(880);
      expect(t.element(find.byType(PersistentMiniPlayerHost)), same(host));
      app.expectSmooth('first playback on desktop');
      final progress = find.byType(PlaybackProgress, skipOffstage: false);
      final state = t.state(progress);
      final atRest = t.getRect(progress);
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      await app.run(700);
      expect(t.state(progress), same(state));
      t.view.resetViewInsets();
      await app.run(780);
      expect(t.state(progress), same(state));
      expect(t.getRect(progress), atRest);
      await app.close();
    },
  );
  testWidgets(
    'short landscape with two system insets keeps the player controls visible',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 24, left: 68, right: 48);
      final app = await FlowTestApp.open(
        t,
        size: const Size(568, 320),
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = app.state.read(playerControllerProvider.notifier);
      await controller.playQueue(sampleTracks);
      await app.run(730);
      for (final scale in [1.0, 1.35]) {
        await app.state.read(appSettingsProvider.notifier).setTextScale(scale);
        await app.run(760);
        final rail = find.byKey(const ValueKey('player-progress'));
        final before = t.getRect(rail);
        await t.tap(find.byKey(const ValueKey('player-sleeve')));
        await app.run(800);
        expect(find.byType(KaraokeLyricsView), findsOneWidget);
        const visible = Rect.fromLTRB(68, 24, 520, 320);
        for (final slot in [
          'player-sleeve',
          'player-caption',
          'player-progress',
          for (int i = 0; i < 5; i++) 'player-button-$i',
        ]) {
          final rect = t.getRect(find.byKey(ValueKey(slot)));
          expect(rect.intersect(visible), rect, reason: slot);
        }
        expect(t.getBottomLeft(find.text('极高 320k').last).dy, lessThan(320));
        await t.tap(rail);
        await t.pump();
        expect(controller.timeline.ratio, closeTo(.5, .004));
        rootNavigatorKey.currentState!.pop();
        await app.run(830);
        expect(t.getRect(rail), before);
      }
      await app.close();
    },
  );

  test(
    'portrait artwork and transport fit the safe viewport at every font size',
    () {
      for (final w in [320.0, 360.0, 390.0, 480.0]) {
        for (final h in [460.0, 506.0, 578.0, 782.0]) {
          for (final scale in [.85, 1.0, 1.35]) {
            for (final error in [0.0, 1.0]) {
              final size = Size(w, h);
              final p = PlayerLayout.resolve(
                size: size,
                textScale: scale,
                split: 0,
                panel: 0,
                errorShare: error,
              );
              expect(p.art.bottom, lessThanOrEqualTo(p.caption.top + .01));
              expect(p.caption.bottom, lessThanOrEqualTo(p.seek.top + .01));
              expect(p.seek.bottom, lessThanOrEqualTo(p.transport.top + .01));
              expect(
                p.transport.bottom,
                lessThanOrEqualTo(p.bottomTabs.top + .01),
              );
              for (final f in [0.0, .24, .49, .70, .92, 1.0]) {
                final q = PlayerLayout.resolve(
                  size: size,
                  textScale: scale,
                  split: 0,
                  panel: f,
                  errorShare: error,
                );
                expect(q.seek, p.seek);
                expect(q.transport, p.transport);
                expect(q.bottomTabs, p.bottomTabs);
                for (final rect in [
                  q.bottomTabs,
                  q.caption,
                  q.art,
                  q.seek,
                  q.transport,
                ]) {
                  expect(rect.intersect(Offset.zero & size), rect);
                }
              }
            }
          }
        }
      }
    },
  );
  for (final (w, h, scale) in [
    (320.0, 568.0, 1.0),
    (360.0, 640.0, 1.35),
    (390.0, 844.0, 1.0),
  ]) {
    testWidgets('real player viewport $w × $h, text $scale', (tester) async {
      tester.view.padding = const FakeViewPadding(top: 38, bottom: 24);
      final app = await FlowTestApp.open(
        tester,
        size: Size(w, h),
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      if (scale != 1) {
        await app.state.read(appSettingsProvider.notifier).setTextScale(scale);
        await app.run(700);
      }
      final dock = find.byType(PersistentMiniPlayerHost);
      final original = tester.element(dock);
      final bottom = tester.getTopLeft(dock).dy;
      final home = find.byType(HomePage);
      // A floating dock covers the scroll viewport, never its last stop.
      expect(tester.getBottomLeft(home).dy, closeTo(h, .01));
      final scroller = find
          .descendant(of: home, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scroller).position;
      position.jumpTo(position.maxScrollExtent);
      await app.run(260);
      final finalItem = find.text('深空纪元有声剧').first;
      expect(tester.getBottomLeft(finalItem).dy, lessThan(bottom - 12));
      expect(finalItem.hitTestable(), findsOneWidget);
      position.jumpTo(0);
      await app.run(170);
      final firstPlaylist = find.text('深夜光学氛围精选').first;
      await tester.ensureVisible(firstPlaylist);
      await app.run(240);
      await tester.tap(firstPlaylist);
      await app.run(780);
      expect(FlowShell.isStacked(FlowTab.home), isTrue);
      expect(tester.element(dock), same(original));
      expect(tester.getTopLeft(dock).dy, greaterThan(bottom));
      final list = find.byKey(const ValueKey('detail_track_list'));
      await tester.drag(list, const Offset(0, -1100));
      await app.run(1150);
      final last = find.descendant(of: list, matching: find.text('无尽地平线'));
      expect(last, findsOneWidget);
      expect(
        tester.getBottomLeft(last).dy,
        lessThan(tester.getTopLeft(dock).dy - 22),
      );
      await FlowShell.back(FlowTab.home);
      await app.run(850);
      final ctrl = app.state.read(playerControllerProvider.notifier);
      await ctrl.playQueue(sampleTracks);
      await app.run(550);
      final art = find.descendant(
        of: find.byKey(const ValueKey('player-sleeve')),
        matching: find.byType(MusicArtwork),
      );
      final node = tester.element(art);
      await tester.tap(
        find.descendant(of: dock, matching: find.text('流光序曲')).last,
      );
      await app.run(780);
      final page = find.byType(NowPlayingPage);
      expect(page, findsOneWidget);
      expect(tester.element(art), same(node));
      final before = tester.getRect(find.text('歌词'));
      await tester.tap(find.text('歌词'));
      await app.run(140);
      await tester.tap(find.text('封面'));
      await app.run(80);
      await tester.tap(find.text('歌词'));
      await app.run(720);
      expect(tester.element(art), same(node));
      expect(tester.getRect(find.text('歌词')), before);
      final lyrics = tester.element(find.byType(KaraokeLyricsView));
      await ctrl.seek(const Duration(milliseconds: 5610));
      await app.run(290);
      tester.view.physicalSize = Size(h, w);
      await app.run(760);
      expect(tester.element(find.byType(KaraokeLyricsView)), same(lyrics));
      await tester.tap(find.text('热评'));
      await app.run(470);
      await tester.tap(find.text('队列'));
      await app.run(550);
      tester.view.physicalSize = Size(w, h);
      await app.run(690);
      await tester.tap(find.text('封面'));
      await app.run(650);
      expect(tester.element(art), same(node));
      await app.close();
    });
  }

  testWidgets(
    'all tabs and keyboard give back space at 135% with narrow width',
    (tester) async {
      tester.view.padding = const FakeViewPadding(top: 36, bottom: 24);
      final app = await FlowTestApp.open(
        tester,
        size: const Size(320, 568),
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await app.state.read(appSettingsProvider.notifier).setTextScale(1.35);
      for (final tab in [
        FlowTab.netease,
        FlowTab.ximalaya,
        FlowTab.settings,
        FlowTab.home,
      ]) {
        await app.go(tab, 620);
        if (tab == FlowTab.netease) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await app.run(660);
          tester.view.resetViewInsets();
          await app.run(630);
        }
      }
      await app.close();
    },
  );

  testWidgets('mini player follows a reversible lift and accepts a slow drag', (
    tester,
  ) async {
    final app = await FlowTestApp.open(
      tester,
      size: FlowTestApp.phone,
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final label = find.descendant(
      of: find.byType(PersistentMiniPlayerHost),
      matching: find.text('流光序曲'),
    );
    final initial = tester.getCenter(label);
    final gesture = await tester.startGesture(initial);
    await gesture.moveBy(const Offset(0, -24));
    await app.run(55);
    await gesture.moveBy(const Offset(0, -45));
    await app.run(65);
    expect(tester.getCenter(label).dy, lessThan(initial.dy - 4));
    await gesture.moveBy(const Offset(0, 50));
    await app.run(190);
    await gesture.up();
    await app.run(680);
    expect(find.byType(NowPlayingPage), findsNothing);
    expect(tester.getCenter(label).dy, closeTo(initial.dy, .5));
    await tester.timedDrag(
      label,
      const Offset(0, -130),
      const Duration(milliseconds: 930),
    );
    await app.run(870);
    expect(find.byType(NowPlayingPage), findsOneWidget);
    await app.close();
  });

  test('wide playback leaves distinct slots for transport, volume, quality and lyrics', () {
    for (final w in [490.0, 568.0, 720.0, 1024.0, 1600.0]) {
      for (final h in [338.0, 420.0, 516.0, 760.0, 1080.0]) {
        final size = Size(w, h);
        final p = PlayerLayout.resolve(
          size: size,
          textScale: 1.35,
          split: 1,
          panel: 1,
          errorShare: 0,
        );
        for (final r in [
          p.art,
          p.caption,
          p.seek,
          p.transport,
          p.volume,
          p.quality,
          p.topTabs,
          p.pane,
        ]) {
          expect(r.intersect(Offset.zero & size), r);
        }
        expect(p.art.overlaps(const Rect.fromLTWH(16, 10, 40, 40)), isFalse);
        expect(p.transport.bottom, lessThanOrEqualTo(p.quality.top));
        expect(p.volume.overlaps(p.quality), isFalse);
        expect(p.volume.overlaps(p.pane), isFalse);
        expect(p.pane.overlaps(p.topTabs), isFalse);
      }
    }
  });

  testWidgets(
    'live sleeve follows a slow reverse and remains mounted through back',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final cover = find.descendant(
        of: find.byType(PersistentMiniPlayerHost),
        matching: find.byType(MusicArtwork),
      );
      final element = t.element(cover);
      final rect = t.getRect(cover);
      final drag = await t.startGesture(rect.center);
      await drag.moveBy(const Offset(0, -32));
      await t.pump();
      await drag.moveBy(const Offset(0, -230));
      await t.pump();
      final page = find.byType(NowPlayingPage);
      final half = t.widget<NowPlayingPage>(page).expansion;
      expect(half, inExclusiveRange(.28, .67));
      expect(t.element(cover), same(element));
      expect(t.getSize(cover).width, greaterThan(rect.width + 40));
      await drag.moveBy(const Offset(0, 98));
      await t.pump();
      expect(t.widget<NowPlayingPage>(page).expansion, lessThan(half));
      await drag.moveBy(const Offset(0, -238));
      await t.pump();
      await drag.up();
      await app.run(820);
      expect(t.element(cover), same(element));
      expect(t.widget<NowPlayingPage>(page).expansion, 1);
      final down = await t.startGesture(t.getCenter(cover));
      await down.moveBy(const Offset(0, 35));
      await t.pump();
      await down.moveBy(const Offset(0, 156));
      await t.pump();
      expect(
        t.widget<NowPlayingPage>(page).expansion,
        inExclusiveRange(.4, .9),
      );
      await down.moveBy(const Offset(0, -145));
      await t.pump();
      await down.up();
      await app.run(680);
      expect(t.element(cover), same(element));
      rootNavigatorKey.currentState!.pop();
      await app.run(800);
      expect(page, findsNothing);
      expect(t.element(cover), same(element));
      expect(t.getRect(cover), rect);
      await app.close();
    },
  );
  testWidgets(
    'reverse album opening before settling and keep the same press target',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final card = find.text('深夜光学氛围精选').first;
      final original = t.element(card);
      final dock = find.byType(PersistentMiniPlayerHost);
      final y = t.getTopLeft(dock).dy;
      await t.tap(card);
      await app.run(100);
      final midway = t.getTopLeft(dock).dy;
      expect(midway, greaterThan(y));
      await FlowShell.back(FlowTab.home);
      await app.run(16);
      expect((t.getTopLeft(dock).dy - midway).abs(), lessThan(15));
      await app.run(850);
      expect(t.element(card), same(original));
      expect(t.getTopLeft(dock).dy, closeTo(y, .1));
      await app.close();
    },
  );
}
