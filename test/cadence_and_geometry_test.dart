import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/home/home_page.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/features/player/player_layout.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flowmusic/widgets/playlist_zoom_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  test('the player eases into its stops with a short, bounded response', () {
    for (final target in [0.0, 1.0]) {
      expect(SurfaceMotion.progress(target), target);
      expect(SurfaceMotion.rebound(target), 0);
      for (final delta in [-1e-6, 1e-6]) {
        expect(
          (SurfaceMotion.progress(target + delta) - target).abs(),
          lessThan(1e-9),
        );
        expect(SurfaceMotion.rebound(target + delta).abs(), lessThan(1e-9));
      }
    }
    var previous = -1.0;
    for (int k = -300; k <= 1300; k++) {
      final p = k / 1000;
      final reveal = SurfaceMotion.progress(p);
      expect(reveal, inInclusiveRange(0, 1));
      expect(reveal, greaterThanOrEqualTo(previous));
      expect(reveal, closeTo(1 - SurfaceMotion.progress(1 - p), 1e-10));
      expect(SurfaceMotion.rebound(p).abs(), lessThan(.04));
      if (p >= .06 && p <= .94) {
        expect(reveal, closeTo(p, .00001));
      }
      previous = reveal;
    }
  });

  testWidgets(
    'opening and closing settle at the same time at every refresh rate',
    (t) async {
      final peaks = <double>[];
      for (final rate in [60, 90, 120, 144]) {
        SpringValue travel(double start) => SpringValue(
          vsync: t,
          value: start,
          spring: Springs.player,
          landing: Springs.landing,
          epsilon: .0008,
        );
        final opening = travel(0)..target = 1;
        final closing = travel(1)..target = 0;
        double peak = 0;
        double? arrival, rest;
        await t.pump();
        var us = 0;
        for (var i = 1; i <= rate; i++) {
          final next = (i * 1000000 / rate).round();
          await t.pump(Duration(microseconds: next - us));
          us = next;
          final p = SurfaceMotion.progress(opening.value);
          expect(p + SurfaceMotion.progress(closing.value), closeTo(1, 1e-8));
          if (p == 1) arrival ??= i / rate;
          final rebound = SurfaceMotion.rebound(opening.value);
          if (rebound > peak) peak = rebound;
          if (!opening.moving && !closing.moving) rest ??= i / rate;
        }
        expect(arrival, inInclusiveRange(.52, .66));
        expect(peak, inInclusiveRange(.007, .016));
        expect(rest, inInclusiveRange(.68, .79));
        expect((opening.value, closing.value), (1.0, 0.0));
        peaks.add(peak);
        opening.dispose();
        closing.dispose();
      }
      for (final peak in peaks) {
        expect(peak, closeTo(peaks.first, .00015));
      }
    },
  );

  test('frame zero and elapsed time agree on 60, 90, 120 and 144 Hz', () {
    final positions = <double>[];
    for (final hz in [60, 90, 120, 144]) {
      final follow = StepClock();
      final delta = SpringScalar(-1);
      expect(follow.advance(Duration.zero), 0);
      for (int i = 1; i <= hz ~/ 3; i++) {
        delta.step(
          follow.advance(Duration(microseconds: (1000000 * i / hz).round())),
          Springs.player,
          epsilon: 1e-8,
        );
      }
      positions.add(1 + delta.x);
      expect(
        follow.advance(const Duration(seconds: 4)),
        lessThanOrEqualTo(.033334),
      );
      follow.reset();
      expect(follow.advance(Duration.zero), 0);
    }
    for (final x in positions.skip(1)) {
      expect(x, closeTo(positions.first, .00001));
    }
  });

  for (final rate in [60, 90, 120, 144]) {
    testWidgets('the whole dock follows a live reversal at $rate Hz', (
      t,
    ) async {
      t.view.display.refreshRate = rate.toDouble();
      addTearDown(t.view.display.resetRefreshRate);
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final surface = find.byKey(const ValueKey('player-surface'));
      final sleeve = find.byKey(const ValueKey('player-sleeve'));
      final caption = find.byKey(const ValueKey('player-caption'));
      final original = t.getRect(sleeve);
      final label = t.getRect(caption).topLeft - t.getRect(surface).topLeft;
      final inset = original.topLeft - t.getRect(surface).topLeft;
      final node = t.element(sleeve);
      await t.tap(sleeve);
      await t.pump();
      int lastUs = 0;
      double? last;
      var moving = 0, returned = 0;
      for (int i = 1; i <= rate * 2; i++) {
        final micros = (1000000 * i / rate).round();
        await t.pump(Duration(microseconds: micros - lastUs));
        lastUs = micros;
        final box = t.getRect(surface);
        final cover = t.getRect(sleeve);
        final y = cover.center.dy;
        if (i == rate ~/ 3) {
          expect(cover.width, greaterThan(original.width * 2));
          await t.binding.handlePopRoute();
          expect(t.getRect(sleeve), cover);
        }
        if (last != null) {
          expect((last - y).abs(), lessThan(3350 / rate), reason: 'frame $i');
          if ((last - y).abs() > .01) moving++;
        }
        if (i > rate ~/ 2 &&
            (box.width - (FlowTestApp.phone.width - 32)).abs() < .001) {
          expect((cover.topLeft - box.topLeft - inset).distance, lessThan(.01));
          expect(
            (t.getRect(caption).topLeft - box.topLeft - label).distance,
            lessThan(.01),
          );
          returned++;
        }
        expect(t.element(sleeve), same(node));
        last = y;
      }
      expect(returned, greaterThan(rate ~/ 2));
      expect(moving, greaterThan(rate * .62));
      expect(t.getRect(sleeve), original);
      await app.close();
    });
  }

  for (final width in [320.0, 400.0, 440.0, 800.0]) {
    testWidgets('the eight tint options occupy balanced rows at $width', (
      t,
    ) async {
      final app = await FlowTestApp.open(
        t,
        size: Size(width, 960),
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await app.go(FlowTab.settings);
      final colors = [
        for (final seed in flowSeedColors)
          t.getRect(find.byKey(ValueKey(seed))),
      ];
      final groups = <int, List<Rect>>{};
      for (final choice in colors) {
        groups.putIfAbsent(choice.center.dy.round(), () => []).add(choice);
        expect(choice.shortestSide, closeTo(44, .00001));
      }
      expect(groups.length, anyOf(1, 2));
      final first = groups.values.first;
      for (final row in groups.values) {
        expect(row.length, 8 ~/ groups.length);
        expect(row.first.left, closeTo(first.first.left, .1));
        expect(row.last.right, closeTo(first.last.right, .1));
        for (var i = 1; i < row.length; i++) {
          expect(row[i].left, greaterThanOrEqualTo(row[i - 1].right - .01));
        }
      }
      await app.close();
    });
  }

  for (final width in [320.0, 400.0, 440.0, 560.0]) {
    testWidgets(
      'hero, page title, playlist grid and both glass bars align at $width',
      (t) async {
        final app = await FlowTestApp.open(
          t,
          size: Size(width, 874),
          platform: TargetPlatform.android,
        );
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final home = find.byType(HomePage);
        final first = find
            .descendant(of: home, matching: find.byType(PlaylistZoomCard))
            .first;
        final dock = t
            .widget<PlaybackSurface>(find.byType(PlaybackSurface))
            .dock;
        final nav = t.getRect(
          find
              .descendant(
                of: find.byType(NavigationDock),
                matching: find.byType(FloatingNavigationBar),
              )
              .first,
        );
        final card = t.getRect(first);
        final heading = t.getTopLeft(find.text('甄选歌单').first);
        final headingLabel = find.descendant(
          of: home,
          matching: find.text('推荐'),
        );
        final picker = find.descendant(
          of: home,
          matching: find.byKey(const ValueKey('source-choice')),
        );
        expect(picker, findsOneWidget);
        final title = t.getTopLeft(
          headingLabel.evaluate().isEmpty ? picker : headingLabel.first,
        );
        expect(t.getRect(picker).right, lessThan(width - 80));
        expect(dock.left, closeTo(nav.left, .05));
        expect(dock.right, closeTo(nav.right, .05));
        expect(heading.dx, closeTo(card.left, .05));
        expect(title.dx, closeTo(card.left, .05));
        expect(dock.left, closeTo(card.left, .05));
        final row = t.widget<TrackArtwork>(
          find.descendant(of: home, matching: find.byType(TrackArtwork)).first,
        );
        expect(row.side, 44);
        expect(row.radius, 10);
        await app.go(FlowTab.settings);
        final glass = find.byType(ChoiceBar<GlassLook>);
        expect(t.getTopLeft(glass).dx, closeTo(dock.left + 16, .05));
        await app.close();
      },
    );
  }

  test('phone player keeps its title, progress, artwork and controls on the same margins', () {
    for (final width in [360.0, 390.0, 430.0, 520.0, 560.0]) {
      final l = PlayerLayout.resolve(
        size: Size(width, 980),
        split: 0,
        panel: 0,
        errorShare: 0,
        textScale: 1,
      );
      expect(l.art.left, closeTo(l.caption.left, .05));
      expect(l.caption.left, closeTo(l.seek.left, .05));
      expect(l.seek.left, closeTo(l.transport.left, .05));
      expect(l.art.right, closeTo(l.caption.right, .05));
      expect(l.bottomTabs.left, closeTo(16, .05));
    }
  });
}
