import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/home/home_page.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/features/player/playback_progress.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flowmusic/widgets/mini_player_dock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/lens_content.dart' show LensGlass;

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  Future<FlowTestApp> open(
    WidgetTester t, {
    Size size = FlowTestApp.phone,
  }) async {
    final app = await FlowTestApp.open(
      t,
      size: size,
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    return app;
  }

  Future<void> step(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('rapid page changes never fade every title to black', (t) async {
    // A fast sequence with four different destinations must not have a
    // frame where even the combined page opacity approaches zero.
    final selected = ValueNotifier(0);
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: ValueListenableBuilder<int>(
            valueListenable: selected,
            builder: (_, index, child) => PageStage(
              index: index,
              itemCount: 4,
              axis: Axis.horizontal,
              pageBuilder: (_, value, active) =>
                  Center(child: Text('Page $value')),
            ),
          ),
        ),
      ),
    );
    double darkest = 1;
    for (final (index, steps) in [
      (1, 4),
      (2, 4),
      (3, 5),
      (0, 7),
      (1, 10),
      (0, 28),
    ]) {
      selected.value = index;
      for (int i = 0; i < steps; i++) {
        await step(t, 1);
        final sum = t
            .widgetList<Fade>(find.byType(Fade))
            .fold(0.0, (a, f) => a + f.opacity);
        if (sum < darkest) darkest = sum;
      }
    }
    expect(darkest, greaterThan(.43));
    await t.pumpWidget(const SizedBox.shrink());
    selected.dispose();
  });

  testWidgets(
    'the shade becomes solid before the optical blur can fade on either path',
    (t) async {
      final app = await open(t);
      final sleeve = find.byKey(const ValueKey('player-sleeve'));
      final surface = find.byKey(const ValueKey('player-surface'));
      final finger = await t.startGesture(t.getCenter(sleeve));
      await finger.moveBy(const Offset(0, -30));
      await t.pump();
      var checks = 0;
      for (final delta in [-9.0, 9.0]) {
        for (int i = 0; i < 39; i++) {
          await finger.moveBy(Offset(0, delta));
          await step(t, 1);
          final fades = find.descendant(
            of: surface,
            matching: find.byType(Fade),
          );
          final shade = find.descendant(
            of: surface,
            matching: find.byType(ColoredBox),
          );
          final lens = t.widget<Fade>(fades.first).opacity;
          if (lens < .999) {
            checks++;
            expect(
              t.widget<ColoredBox>(shade.first).color.a,
              closeTo(1, .002),
              reason: 'Crisp list text must never leak through the fading lens',
            );
          }
        }
      }
      expect(checks, greaterThan(5));
      await finger.cancel();
      await step(t, 80);
      await app.close();
    },
  );

  testWidgets(
    'one glass surface continuously opens, closes and reverses with the track',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 48, bottom: 32);
      final app = await open(t);
      final dock = t.widget<PlaybackSurface>(find.byType(PlaybackSurface)).dock;
      final background = find.byKey(const ValueKey('player-surface'));
      final tint = find.byKey(const ValueKey('player-art-blend'));
      final cover = find.byKey(const ValueKey('player-sleeve'));
      final rect = t.getRect(background);
      final anchor = t.element(background);
      final full = Offset.zero & FlowTestApp.phone;
      expect(rect, dock);
      final path = <Rect>[rect];
      final blends = <double>[0];
      Future<void> follow(int n) async {
        for (int i = 0; i < n; i++) {
          await step(t, 1);
          expect(t.element(background), same(anchor));
          final next = t.getRect(background);
          final sleeve = t.getRect(cover);
          expect(next.inflate(1).contains(sleeve.topLeft), isTrue);
          expect(next.inflate(1).contains(sleeve.bottomRight), isTrue);
          for (final delta in [
            next.top - path.last.top,
            next.bottom - path.last.bottom,
          ]) {
            expect(delta.abs(), lessThan(51));
          }
          path.add(next);
          final blend = t.widget<Opacity>(tint).opacity;
          expect((blend - blends.last).abs(), lessThan(.117));
          blends.add(blend);
        }
      }

      await t.tap(cover);
      await follow(9);
      expect(blends.last, inExclusiveRange(.04, .62));
      await follow(36);
      expect(path.last, full);
      await t.tap(find.byKey(const ValueKey('player-close')));
      await follow(13);
      expect(
        path.last.height,
        inExclusiveRange(rect.height + 88, full.height - 24),
      );
      await t.tap(find.byKey(const ValueKey('player-caption')));
      await follow(49);
      expect(path.last, full);
      await t.tap(find.byKey(const ValueKey('player-close')));
      await follow(86);
      expect(path.last, rect);
      expect(blends.last, 0);
      expect(find.byType(NowPlayingPage), findsNothing);
      await app.close();
    },
  );

  testWidgets(
    'a tap gives the cover room to travel without racing through the first frames',
    (t) async {
      final app = await open(t);
      final sleeve = find.byKey(const ValueKey('player-sleeve'));
      final ys = [t.getCenter(sleeve).dy];
      await t.tap(sleeve);
      for (int i = 0; i < 52; i++) {
        await step(t, 1);
        ys.add(t.getCenter(sleeve).dy);
      }
      final length = ys.first - ys.last;
      final progress = [for (final y in ys) (ys.first - y) / length];
      final steps = [
        for (int i = 1; i < ys.length; i++) progress[i] - progress[i - 1],
      ];
      final fastest = steps.reduce((a, b) => a > b ? a : b);
      expect(
        fastest,
        lessThan(.073),
        reason: 'The sleeve moved over 7.3% of its trip in one 16ms frame',
      );
      expect(progress[9], inInclusiveRange(.20, .42));
      expect(progress[19], inInclusiveRange(.62, .85));
      expect(progress[27], inInclusiveRange(.87, .992));
      expect(
        t.widget<NowPlayingPage>(find.byType(NowPlayingPage)).expansion,
        1,
      );
      await app.close();
    },
  );

  testWidgets(
    'list blur follows the rounded glass instead of cutting a line across the viewport',
    (t) async {
      final app = await open(t);
      final shell = find.byType(FlowShell);
      expect(
        find.descendant(of: shell, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      final effect = find.descendant(
        of: find.byKey(const ValueKey('player-surface')),
        matching: find.byType(LiquidGlass),
      );
      expect(effect, findsOneWidget);
      final glass = t.widget<LiquidGlass>(effect);
      expect(glass.style.blur, greaterThan(8));
      expect(glass.style.localContrast, isTrue);
      expect(glass.borderRadius!.topLeft.x, greaterThan(20));
      await app.state
          .read(appSettingsProvider.notifier)
          .setGlassLook(GlassLook.opaque);
      await step(t, 35);
      expect(effect, findsNothing);
      await app.close();
    },
  );

  for (final tab in ['队列', '热评', '歌词']) {
    testWidgets(
      'a pull from the top of $tab hands off to the player, with cancel recovery',
      (t) async {
        final app = await open(t);
        final player = app.state.read(playerControllerProvider.notifier);
        await player.playQueue([for (int i = 0; i < 5; i++) ...sampleTracks]);
        await step(t, 26);
        final sleeve = find.byKey(const ValueKey('player-sleeve'));
        final node = t.element(sleeve);
        await t.tap(sleeve);
        await step(t, 65);
        await t.tap(find.text(tab).first);
        await step(t, 72);
        final page = find.byType(NowPlayingPage);
        final pane = find.byKey(const ValueKey('player-pane'));
        final scroll = find
            .descendant(of: pane, matching: find.byType(Scrollable))
            .first;
        final position = t.state<ScrollableState>(scroll).position;
        position.jumpTo(position.minScrollExtent);
        await step(t, 4);
        final start = t.getTopLeft(pane) + const Offset(135, 86);
        for (final cancel in [true, false]) {
          final drag = await t.startGesture(start);
          for (int i = 0; i < 13; i++) {
            await drag.moveBy(const Offset(0, 22));
            await step(t, 1);
          }
          expect(
            t.widget<NowPlayingPage>(page).expansion,
            inExclusiveRange(.26, .72),
          );
          if (cancel) {
            await drag.cancel();
            await step(t, 77);
            expect(t.widget<NowPlayingPage>(page).expansion, 1);
          } else {
            await drag.up();
            await step(t, 79);
            expect(page, findsNothing);
            expect(t.element(sleeve), same(node));
          }
        }
        await app.close();
      },
    );
  }

  testWidgets(
    'returning to a scrolled queue keeps the same row and does not restart the panel',
    (t) async {
      final app = await open(t);
      final ctrl = app.state.read(playerControllerProvider.notifier);
      await ctrl.playQueue([for (int i = 0; i < 6; i++) ...sampleTracks]);
      await step(t, 30);
      final sleeve = find.byKey(const ValueKey('player-sleeve'));
      await t.tap(sleeve);
      await step(t, 54);
      await t.tap(find.text('队列'));
      await step(t, 52);
      final queue = find
          .descendant(
            of: find.byType(NowPlayingPage),
            matching: find.byType(CustomScrollView),
          )
          .first;
      final scroll = find
          .descendant(of: queue, matching: find.byType(Scrollable))
          .first;
      final original = t.state<ScrollableState>(scroll);
      original.position.jumpTo(427);
      await step(t, 12);
      expect(original.position.pixels, closeTo(427, 1));
      rootNavigatorKey.currentState!.pop();
      await step(t, 53);
      expect(find.byType(NowPlayingPage), findsNothing);
      await t.tap(sleeve);
      await step(t, 56);
      expect(t.state<ScrollableState>(scroll).position.pixels, closeTo(427, 1));
      expect(t.state(scroll), same(original));
      await app.close();
    },
  );
  testWidgets(
    'sideways scrubbing on the player lens cannot also dismiss the player',
    (t) async {
      final app = await open(t);
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await step(t, 55);
      final nav = find.descendant(
        of: find.byType(NowPlayingPage),
        matching: find.byType(FloatingNavigationBar),
      );
      final rect = t.getRect(nav);
      final finger = await t.startGesture(
        Offset(rect.left + 45, rect.center.dy),
      );
      await finger.moveBy(const Offset(50, -5));
      await step(t, 4);
      await finger.moveBy(const Offset(224, 150));
      await step(t, 12);
      await finger.up();
      await step(t, 50);
      expect(
        t.widget<NowPlayingPage>(find.byType(NowPlayingPage)).expansion,
        1,
      );
      expect(t.widget<FloatingNavigationBar>(nav).selectedIndex, 3);
      await app.close();
    },
  );

  testWidgets(
    'keyboard traversal brings a covered action above the two floating bars',
    (t) async {
      final old = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = old);
      final app = await open(t);
      final scroll = find
          .descendant(
            of: find.byType(HomePage),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = t.state<ScrollableState>(scroll).position;
      final dock = t.getRect(find.byType(PersistentMiniPlayerHost));
      position.jumpTo(position.maxScrollExtent);
      await step(t, 22);
      final label = find.text('深空纪元有声剧').first;
      position.jumpTo(
        position.pixels - (dock.center.dy - t.getCenter(label).dy),
      );
      await step(t, 4);
      expect(t.getCenter(label).dy, greaterThan(dock.top));
      final focus = Focus.of(t.element(label));
      focus.requestFocus();
      await step(t, 42);
      expect(focus.hasFocus, isTrue);
      expect(t.getBottomLeft(label).dy, lessThan(dock.top));
      expect(label.hitTestable(), findsOneWidget);
      await app.close();
    },
  );

  testWidgets(
    'play and pause use one moving symbol and expose only the active row as playing',
    (t) async {
      final app = await open(t);
      final symbol = find.byKey(const ValueKey('play-pause-symbol'));
      final title = find
          .descendant(of: find.byType(HomePage), matching: find.text('流光序曲'))
          .first;
      final before = t.getRect(title);
      expect(symbol, findsOneWidget);
      final node = t.element(symbol);
      final toggle = find.byKey(const ValueKey('player-button-2'));
      final playing = find.descendant(
        of: find.byType(HomePage),
        matching: find.bySemanticsLabel(RegExp('正在播放')),
      );
      expect(playing, findsNothing);
      await t.tap(toggle);
      await step(t, 13);
      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);
      expect(playing, findsOneWidget);
      expect(t.element(symbol), same(node));
      final pauseCenter = t.getCenter(toggle);
      await t.tap(toggle);
      await step(t, 4);
      await t.tap(toggle);
      await step(t, 4);
      await t.tap(toggle);
      await step(t, 41);
      expect(t.getCenter(toggle), pauseCenter);
      expect(t.element(symbol), same(node));
      expect(playing, findsNothing);
      expect(t.getRect(title), before);
      await app.close();
    },
  );
  testWidgets(
    'horizontal tab drags are continuous without flickering, duplicating or resetting the lens on first use',
    (t) async {
      final app = await open(t);
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await step(t, 51);
      final nav = find.descendant(
        of: find.byType(NowPlayingPage),
        matching: find.byType(FloatingNavigationBar),
      );
      final controller = t.state(nav);
      final lens = find
          .descendant(of: nav, matching: find.byType(LensGlass))
          .first;
      double current() => t.getCenter(lens).dx;
      final a = current();
      await t.tap(find.text('歌词'));
      await step(t, 5);
      final b = current();
      expect(b, greaterThan(a));
      expect(b, lessThan(t.getCenter(find.text('歌词')).dx));
      expect(t.state(nav), same(controller));
      await t.tap(find.text('封面'));
      await step(t, 1);
      expect((current() - b).abs(), lessThan(20));
      await step(t, 58);
      expect(current(), closeTo(a, 1));
      expect(find.text('歌词'), findsOneWidget);
      await app.close();
    },
  );

  testWidgets(
    'shuffle and repeat are direct actions and the queue remains one tap away',
    (t) async {
      final app = await open(t);
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await step(t, 52);
      final controller = app.state.read(playerControllerProvider.notifier);
      await controller.seek(const Duration(seconds: 29));
      final left = find.byKey(const ValueKey('player-button-0'));
      final right = find.byKey(const ValueKey('player-button-4'));
      final before = t.getCenter(find.byKey(const ValueKey('player-button-2')));
      PlaybackRepeatMode mode() =>
          app.state.read(playerControllerProvider).repeatMode;
      await t.tap(left);
      await step(t, 7);
      expect(mode(), PlaybackRepeatMode.shuffle);
      await t.tap(right);
      await step(t, 7);
      expect(mode(), PlaybackRepeatMode.repeatOne);
      await t.tap(left);
      await step(t, 7);
      await t.tap(left);
      await step(t, 7);
      expect(mode(), PlaybackRepeatMode.repeatOne);
      await t.tap(right);
      await step(t, 42);
      expect(mode(), PlaybackRepeatMode.loopAll);
      expect(controller.timeline.value, 29000);
      expect(
        t.getCenter(find.byKey(const ValueKey('player-button-2'))),
        before,
      );
      await t.tap(find.text('队列'));
      await step(t, 42);
      expect(
        find.descendant(
          of: find.byType(NowPlayingPage),
          matching: find.text('玻璃海面'),
        ),
        findsOneWidget,
      );
      await app.close();
    },
  );

  testWidgets(
    'changing the preferred quality while paused is reflected before the source loads',
    (t) async {
      final app = await open(t);
      final state = app.state.read(appSettingsProvider.notifier);
      await state.setPreferredQuality(AudioQualityLevel.higher);
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await step(t, 54);
      expect(find.text('较高 192k'), findsOneWidget);
      expect(app.state.read(playerControllerProvider).isPlaying, isFalse);
      await app.close();
    },
  );
  testWidgets(
    'reduced motion accepts a selection without a trailing lens or moving the bar',
    (t) async {
      final app = await open(t);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await step(t, 3);
      await t.tap(find.byKey(const ValueKey('player-caption')));
      await step(t, 2);
      final nav = find.descendant(
        of: find.byType(NowPlayingPage),
        matching: find.byType(FloatingNavigationBar),
      );
      final press = await t.startGesture(t.getCenter(find.text('热评').first));
      await step(t, 5);
      final lens = find
          .descendant(of: nav, matching: find.byType(LensGlass))
          .first;
      expect(t.widget<LensGlass>(lens).lift, 0);
      await press.up();
      await step(t, 1);
      expect(t.widget<FloatingNavigationBar>(nav).selectedIndex, 2);
      expect(
        t.getCenter(lens).dx,
        closeTo(t.getCenter(find.text('热评').first).dx, 1),
      );
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await app.close();
    },
  );

  testWidgets(
    'glass styles fit on one line, change directly and leave room for color',
    (t) async {
      final app = await open(t);
      await app.go(FlowTab.settings);
      final bar = find.byType(ChoiceBar<GlassLook>);
      expect(find.textContaining('拖一拖'), findsNothing);
      expect(bar, findsOneWidget);
      expect(t.getSize(bar).height, lessThanOrEqualTo(54));
      final other = find.text('流光色彩与明暗');
      expect(t.getTopLeft(other).dy - t.getTopLeft(bar).dy, lessThan(122));
      for (final look in [
        GlassLook.frosted,
        GlassLook.opaque,
        GlassLook.clear,
      ]) {
        await t.tap(
          find.descendant(of: bar, matching: find.text(look.label)).first,
        );
        await step(t, 18);
        expect(app.state.read(appSettingsProvider).glassLook, look);
      }
      await app.close();
    },
  );

  testWidgets(
    'settings uses the actual floating inset once at the bottom of the list',
    (t) async {
      final app = await open(t);
      await app.go(FlowTab.settings);
      final page = find
          .descendant(
            of: find.byType(SectionsView),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = t.state<ScrollableState>(page).position;
      for (int i = 0; i < 2; i++) {
        position.jumpTo(position.maxScrollExtent);
        await step(t, 28);
      }
      final slider = find.byType(Slider);
      expect(slider, findsOneWidget);
      final gap =
          t.getTopLeft(find.byType(PersistentMiniPlayerHost)).dy -
          t.getBottomLeft(find.text('启动时检查更新')).dy;
      expect(gap, inInclusiveRange(8, 138));
      expect(slider.hitTestable(), findsOneWidget);
      expect(find.text('启动时检查更新').hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('update-action')).hitTestable(),
        findsOneWidget,
      );
      await app.close();
    },
  );

  testWidgets(
    'compact lyrics keep a four-character title legible at a large text scale',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 42, bottom: 48);
      final app = await open(t, size: const Size(320, 568));
      await app.state.read(appSettingsProvider.notifier).setTextScale(1.35);
      await step(t, 48);
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await step(t, 55);
      await t.tap(find.text('歌词'));
      await step(t, 54);
      final caption = find.byKey(const ValueKey('player-caption'));
      final title = find.descendant(of: caption, matching: find.text('流光序曲'));
      expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
      final artist = find.descendant(of: caption, matching: find.text('星河乐团'));
      expect(
        t.renderObject<RenderParagraph>(artist).didExceedMaxLines,
        isFalse,
      );
      final trigger = find.byKey(const ValueKey('player-quality'));
      expect(t.getRect(trigger).overlaps(t.getRect(caption)), isFalse);
      await t.tap(trigger);
      await step(t, 46);
      expect(find.text('极高 · 320k'), findsOneWidget);
      await app.close();
    },
  );

  testWidgets(
    'short wide home keeps the title and actions usable above the floating bar',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 24, left: 48, right: 48);
      final app = await open(t, size: const Size(568, 320));
      await app.state.read(appSettingsProvider.notifier).setTextScale(1.35);
      await step(t, 54);
      final dockTop = t.getTopLeft(find.byType(PersistentMiniPlayerHost)).dy;
      expect(find.byKey(const ValueKey('home_shelves')), findsOneWidget);
      final title = find.text('网易云 · 最近播放');
      expect(t.getBottomRight(title).dy, lessThan(dockTop));
      for (final icon in [Glyphs.search, AppGlyphs.refresh]) {
        final target = find
            .byWidgetPredicate((w) => w is GlyphIcon && w.glyph == icon)
            .hitTestable()
            .first;
        final rect = t.getRect(target);
        expect(rect.right, lessThanOrEqualTo(568 - 48));
        expect(rect.top, greaterThanOrEqualTo(24));
        expect(rect.bottom, lessThan(dockTop));
      }
      await app.close();
    },
  );

  testWidgets(
    'the status and system button insets follow the dark full player over a light page',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 42, bottom: 48);
      t.view.viewPadding = const FakeViewPadding(top: 42, bottom: 48);
      final app = await open(t);
      await app.state
          .read(appSettingsProvider.notifier)
          .setThemeMode(ThemeMode.light);
      await step(t, 52);
      (Brightness?, Brightness?) systemInk() {
        final layer = RendererBinding.instance.renderViews.first.debugLayer!;
        final upper = layer.find<SystemUiOverlayStyle>(const Offset(208, 20));
        final lower = layer.find<SystemUiOverlayStyle>(const Offset(208, 807));
        return (
          upper?.statusBarIconBrightness,
          lower?.systemNavigationBarIconBrightness,
        );
      }

      expect(systemInk(), (Brightness.dark, Brightness.dark));
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await step(t, 54);
      expect(systemInk(), (Brightness.light, Brightness.light));
      await t.tap(find.text('歌词'));
      await step(t, 53);
      expect(systemInk(), (Brightness.light, Brightness.light));
      rootNavigatorKey.currentState!.pop();
      await step(t, 58);
      expect(systemInk(), (Brightness.dark, Brightness.dark));
      await app.close();
    },
  );

  testWidgets(
    'a song can scroll behind the glass, but the last row clears both controls at rest',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 44, bottom: 32);
      final app = await open(t);
      final home = find.byType(HomePage);
      final dock = find.byType(PersistentMiniPlayerHost);
      final scroll = find
          .descendant(of: home, matching: find.byType(Scrollable))
          .first;
      final position = t.state<ScrollableState>(scroll).position;
      final origin = t.getRect(dock);
      expect(
        t.getBottomLeft(home).dy,
        greaterThan(origin.bottom),
        reason: 'A solid footer cannot refract a list outside its viewport',
      );
      final last = find.text('深空纪元有声剧');
      position.jumpTo(position.maxScrollExtent);
      await step(t, 28);
      expect(t.getBottomLeft(last).dy, lessThanOrEqualTo(origin.top - 12));
      final travel = origin.center.dy - t.getCenter(last).dy;
      position.jumpTo(position.maxScrollExtent - travel);
      await step(t, 3);
      expect(t.getCenter(last).dy, closeTo(origin.center.dy, 1.5));
      expect(t.getRect(dock), origin);
      // A tap on the floating transport must never open the tile behind it.
      await t.tap(find.byKey(const ValueKey('player-button-2')));
      await step(t, 38);
      expect(FlowShell.isStacked(FlowTab.home), isFalse);
      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);
      await app.close();
    },
  );

  testWidgets(
    'the mini transport transmits the page and lights at the touch even on a cancelled tap',
    (t) async {
      final app = await open(t);
      final dock = find.byType(PersistentMiniPlayerHost);
      final pane = find
          .descendant(of: dock, matching: find.byType(LiquidGlass))
          .first;
      final glass = t.widget<LiquidGlass>(pane);
      expect(
        glass.style.tint.a,
        lessThan(.55),
        reason: 'The tint alone cannot cover most of the backdrop',
      );
      final press = await t.startGesture(
        t.getCenter(find.byKey(const ValueKey('player-caption'))),
      );
      await step(t, 9);
      expect(
        t.widget<LiquidGlass>(pane).glow?.strength ?? 0,
        greaterThan(.001),
      );
      await press.cancel();
      await step(t, 48);
      expect(t.widget<LiquidGlass>(pane).glow?.strength ?? 0, lessThan(.001));
      expect(find.byType(NowPlayingPage), findsNothing);
      await app.close();
    },
  );

  for (final size in [FlowTestApp.phone, FlowTestApp.landscapePhone]) {
    testWidgets(
      'player navigation follows a sliding lens, releases once and can be cancelled at $size',
      (t) async {
        final app = await open(t, size: size);
        final controller = app.state.read(playerControllerProvider.notifier);
        await controller.playQueue(sampleTracks);
        await step(t, 35);
        final rail = find.byType(PlaybackProgress);
        final progress = t.state(rail);
        await t.tap(find.byKey(const ValueKey('player-sleeve')));
        await step(t, 58);
        final nav = find.descendant(
          of: find.byType(NowPlayingPage),
          matching: find.byType(FloatingNavigationBar),
        );
        expect(
          nav,
          findsOneWidget,
          reason: 'The now playing panel needs the same lifting lens as home',
        );
        Finder button(String label) =>
            find.descendant(of: nav, matching: find.text(label)).first;
        // In the horizontal bar the title follows an icon, so its ink
        // center is not the center of the destination's touch area.
        Offset center(String label) => t.getCenter(
          find
              .ancestor(
                of: button(label),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Semantics &&
                      w.properties.button == true &&
                      w.properties.label == label,
                ),
              )
              .first,
        );
        final first = size == FlowTestApp.phone ? '封面' : '歌词';
        final bar = t.widget<FloatingNavigationBar>(nav);
        final lens = find
            .descendant(of: nav, matching: find.byType(LensGlass))
            .first;
        final start = center(first);
        final end = center('队列');
        final pointer = await t.startGesture(start);
        await step(t, 14);
        expect(t.widget<LensGlass>(lens).lift, greaterThan(.80));
        for (int i = 1; i <= 15; i++) {
          await pointer.moveTo(Offset.lerp(start, end, i / 15)!);
          await step(t, 1);
          expect(t.widget<FloatingNavigationBar>(nav).selectedIndex, 0);
          expect(
            t.widget<NowPlayingPage>(find.byType(NowPlayingPage)).expansion,
            1,
          );
        }
        await step(t, 22);
        expect(t.getCenter(lens).dx, closeTo(end.dx, 5));
        await pointer.up();
        await step(t, 53);
        expect(
          t.widget<FloatingNavigationBar>(nav).selectedIndex,
          bar.destinations.length - 1,
        );
        final cancel = await t.startGesture(end);
        await cancel.moveTo(start);
        await step(t, 10);
        await cancel.cancel();
        await step(t, 56);
        expect(
          t.widget<FloatingNavigationBar>(nav).selectedIndex,
          bar.destinations.length - 1,
        );
        expect(t.state(rail), same(progress));
        expect(controller.timeline.epoch, greaterThan(0));
        await app.close();
      },
    );
  }

  testWidgets(
    'theme choices use the same lens without changing settings on a vertical scroll',
    (t) async {
      final app = await open(t);
      await app.go(FlowTab.settings);
      final choice = find.text('跟随系统').first;
      await t.ensureVisible(choice);
      await step(t, 30);
      final nav = find.ancestor(
        of: choice,
        matching: find.byType(FloatingNavigationBar),
      );
      expect(nav, findsOneWidget);
      final original = app.state.read(appSettingsProvider).themeMode;
      final pointer = await t.startGesture(t.getCenter(choice));
      await step(t, 2);
      await pointer.moveBy(const Offset(4, -38));
      await step(t, 3);
      await pointer.moveBy(const Offset(90, -55));
      await pointer.up();
      await step(t, 56);
      expect(app.state.read(appSettingsProvider).themeMode, original);
      await app.close();
    },
  );
}
