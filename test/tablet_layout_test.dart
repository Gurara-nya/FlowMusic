import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/features/player/player_layout.dart';
import 'package:flowmusic/features/player/playback_progress.dart';
import 'package:flowmusic/widgets/playlist_zoom_card.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  const portrait = Size(800, 1280);
  const landscape = Size(1280, 800);
  Finder key(String id) => find.byKey(ValueKey(id));

  test('tablet player uses width for transport in portrait and separates the columns in landscape', () {
    for (final size in [
      const Size(600, 910),
      const Size(700, 1000),
      const Size(768, 1024),
      portrait,
      const Size(1024, 1366),
      const Size(912, 744),
      landscape,
      const Size(1536, 1080),
    ]) {
      for (final scale in [1.0, 1.35]) {
        expect(PlayerLayout.isWide(size), isTrue);
        final l = PlayerLayout.resolve(
          size: size,
          textScale: scale,
          split: 1,
          panel: 1,
          errorShare: 1,
        );
        final slots = [
          l.art,
          l.caption,
          l.pane,
          l.seek,
          l.transport,
          l.volume,
          l.quality,
          l.topTabs,
          l.error,
          const Rect.fromLTWH(16, 10, 40, 40),
        ];
        for (final (i, slot) in slots.indexed) {
          expect(slot.isEmpty, isFalse);
          expect(
            slot.intersect(Offset.zero & size),
            slot,
            reason: '$size $slot',
          );
          for (final other in slots.skip(i + 1)) {
            expect(slot.overlaps(other), isFalse, reason: '$size $slot $other');
          }
        }
        if (size.height > size.width) {
          expect(l.art.right, lessThan(l.caption.left));
          expect(l.pane.top, greaterThan(l.art.bottom));
          expect(l.pane.width, greaterThan(size.width * .72));
          expect(l.pane.height, greaterThan(size.height * .36));
        } else {
          expect(l.art.right, lessThan(l.pane.left));
          expect(l.pane.height, greaterThan(size.height * .66));
        }
      }
    }
  });
  test(
    'near-square tablet windows never leave the reading pane across controls',
    () {
      final issues = <String, String>{};
      for (final width in [
        600.0,
        640.0,
        720.0,
        752.0,
        800.0,
        834.0,
        912.0,
        1080.0,
        1200.0,
      ]) {
        for (double height = 602; height <= 1480; height += 19) {
          final size = Size(width, height);
          if (!PlayerLayout.isWide(size)) continue;
          for (final scale in [1.0, 1.35]) {
            for (final progress in <double?>[
              null,
              for (int i = 0; i <= 24; i++) i / 24,
            ]) {
              final p = PlayerLayout.resolve(
                size: size,
                textScale: scale,
                split: 1,
                panel: 0,
                errorShare: 1,
                tabletProgress: progress,
              );
              final items = {
                'art': p.art,
                'caption': p.caption,
                'transport': p.transport,
                'position': p.seek,
                'volume': p.volume,
                'quality': p.quality,
                'tabs': p.topTabs,
                'content': p.pane,
                'error': p.error,
              };
              final seen = <String, Rect>{};
              for (final item in items.entries) {
                final r = item.value;
                if (r.isEmpty ||
                    r.left < 0 ||
                    r.top < 0 ||
                    r.right > width + .01 ||
                    r.bottom > height + .01) {
                  issues.putIfAbsent('bounds ${item.key}', () => '$size $r');
                }
                for (final other in seen.entries) {
                  if (other.value.overlaps(r)) {
                    issues.putIfAbsent(
                      '${item.key} with ${other.key}',
                      () => '$size text $scale at $progress',
                    );
                  }
                }
                seen[item.key] = r;
              }
            }
          }
        }
      }
      expect(issues, isEmpty);
    },
  );
  Future<FlowTestApp> open(WidgetTester t, Size size) async {
    t.view.padding = const FakeViewPadding(top: 28, bottom: 52);
    final app = await FlowTestApp.open(
      t,
      size: size,
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    return app;
  }

  testWidgets(
    'rotation keeps a single live tablet transport, selected queue and scroll offset',
    (t) async {
      final app = await open(t, portrait);
      await app.state.read(playerControllerProvider.notifier).playQueue([
        for (int i = 0; i < 8; i++) ...sampleTracks,
      ]);
      await app.run(330);
      final cover = key('player-sleeve');
      final sleeve = t.element(cover);
      final rail = t.state(find.byType(PlaybackProgress));
      await t.tap(cover);
      await app.run(1000);
      expect(
        t.getRect(cover).right,
        lessThan(t.getRect(key('player-caption')).left),
      );
      expect(
        t.getRect(key('player-pane')).top,
        greaterThan(t.getRect(cover).bottom),
      );
      await t.tap(find.text('队列').first);
      await app.run(850);
      final scroll = find
          .descendant(of: key('player-pane'), matching: find.byType(Scrollable))
          .first;
      final position = t.state<ScrollableState>(scroll).position;
      position.jumpTo(306);
      await app.run(220);
      for (final size in [landscape, const Size(950, 730), portrait]) {
        t.view.physicalSize = size;
        await app.run(1100);
        expect(t.takeException(), isNull);
        expect(t.element(cover), same(sleeve));
        expect(t.state(find.byType(PlaybackProgress)), same(rail));
        expect(t.state<ScrollableState>(scroll).position, same(position));
        expect(position.pixels, closeTo(306, 1));
        expect(
          t.getRect(cover).overlaps(t.getRect(key('player-pane'))),
          isFalse,
        );
        final nav = find.descendant(
          of: find.byType(NowPlayingPage),
          matching: find.byType(FloatingNavigationBar),
        );
        expect(t.widget<FloatingNavigationBar>(nav).selectedIndex, 2);
      }
      await app.close();
    },
  );
  testWidgets(
    'portrait shelves show whole covers and both song columns including their controls',
    (t) async {
      final app = await open(t, portrait);
      await app.go(FlowTab.netease);
      final band = key('featured-records');
      expect(band, findsOneWidget);
      final illustrations = find.descendant(
        of: band,
        matching: find.byType(MusicArtwork),
      );
      expect(illustrations, findsNWidgets(3));
      final spread = t.getRect(band);
      for (final frame in illustrations.evaluate()) {
        final cover = t.getRect(find.byElementPredicate((e) => e == frame));
        expect(spread.inflate(14).contains(cover.center), isTrue);
      }
      final shelves = find.byType(PlaylistShelf);
      final cards = find.descendant(
        of: shelves.first,
        matching: find.byType(PlaylistZoomCard),
      );
      expect(cards, findsNWidgets(samplePlaylists.length));
      final inner = t.getRect(shelves.first);
      expect(t.getTopRight(cards.last).dx, lessThanOrEqualTo(inner.right - 16));
      expect(
        t.getTopRight(cards.last).dx,
        greaterThanOrEqualTo(inner.right - 42),
      );
      final last = find.text(sampleTracks.last.name).first;
      expect(t.getTopRight(last).dx, lessThan(inner.right - 40));
      await app.close();
    },
  );
  testWidgets(
    'wide collection pins metadata, keeps its song list through rotation, supports pull down',
    (t) async {
      final app = await open(t, landscape);
      final album = find.text('深夜光学氛围精选').first;
      await t.ensureVisible(album);
      await app.run(180);
      await t.tap(album);
      await app.run(1200);
      final list = key('detail_track_list');
      final info = key('detail_side_info');
      expect(info, findsOneWidget);
      expect(t.getRect(info).right, lessThanOrEqualTo(t.getRect(list).left));
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final position = t.state<ScrollableState>(scroll).position;
      final box = t.getRect(info);
      await t.drag(list, const Offset(0, -160));
      await app.run(400);
      expect(t.getRect(info), box);
      for (final size in [portrait, landscape]) {
        t.view.physicalSize = size;
        await app.run(1100);
        expect(t.state<ScrollableState>(scroll).position, same(position));
        expect(t.takeException(), isNull);
      }
      position.jumpTo(0);
      await app.run(160);
      await t.timedDragFrom(
        t.getTopLeft(list) + const Offset(80, 158),
        const Offset(0, 346),
        const Duration(milliseconds: 429),
      );
      await app.run(1200);
      expect(list, findsNothing);
      await app.close();
    },
  );
}
