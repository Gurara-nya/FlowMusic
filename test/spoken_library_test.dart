import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/spoken/spoken_shelf.dart';
import 'package:flowmusic/core/spoken/ximalaya_site.dart';
import 'package:flowmusic/core/spoken/source.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

class _Catalog extends FakeNeteaseClient {
  int requests = 0;
  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async {
    requests++;
    return super.search(keyword);
  }
}

void main() {
  setUpAll(loadFonts);
  test(
    'episode and album bookmarks with the same numeric ID survive restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer build() => ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      var root = build();
      final shelf = root.read(spokenShelfProvider.notifier);
      const album = SpokenRef(SpokenKind.album, 312);
      const episode = SpokenRef(SpokenKind.episode, 312);
      await Future.wait([
        shelf.visit(album, '逐风之旅_喜马拉雅', toggle: true),
        shelf.visit(episode, '第一集'),
        shelf.visit(episode, '第一集', toggle: true),
      ]);
      for (int i = 1; i <= 44; i++) {
        await shelf.visit(SpokenRef(SpokenKind.episode, i), '第 $i 集');
      }
      expect(root.read(spokenShelfProvider), hasLength(42));
      await shelf.clearVisits();
      await root.read(flowSourceProvider.notifier).select(FlowSource.spoken);
      root.dispose();
      await prefs.reload();
      root = build();
      addTearDown(root.dispose);
      expect(root.read(flowSourceProvider), FlowSource.spoken);
      final saved = root.read(spokenShelfProvider);
      expect(saved.map((item) => item.title), ['第一集', '逐风之旅']);
      expect(saved.map((item) => item.page), [episode, album]);
      expect(saved.every((item) => item.saved), true);
    },
  );
  for (final size in [const Size(320, 568), FlowTestApp.wide]) {
    testWidgets(
      'two sources share tab navigation and keep queries private at $size',
      (t) async {
        final catalog = _Catalog();
        final app = await FlowTestApp.open(
          t,
          size: size,
          platform: TargetPlatform.android,
          client: catalog,
        );
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final labels = find.descendant(
          of: find.byKey(const ValueKey('source-choice')),
          matching: find.text('喜马拉雅'),
        );
        expect(labels.hitTestable(), findsOneWidget);
        await t.tap(labels.hitTestable());
        await app.run(1050);
        expect(app.state.read(flowSourceProvider), FlowSource.spoken);
        expect(find.byKey(const ValueKey('spoken-home')), findsOneWidget);
        expect(app.state.read(spokenWindowProvider).created, isFalse);
        await app.go(FlowTab.library);
        expect(find.text('我的订阅'), findsOneWidget);
        await app.go(FlowTab.explore);
        final search = find
            .byWidgetPredicate(
              (w) => w is GlyphIcon && w.glyph == Glyphs.search,
            )
            .hitTestable();
        await t.tap(search.first);
        await app.run(850);
        await t.enterText(find.byType(EditableText), '建筑之声');
        await app.run(750);
        expect(catalog.requests, 0);
        expect(app.state.read(spokenWindowProvider).created, isFalse);
        expect(find.textContaining('建筑之声'), findsWidgets);
        await t.binding.handlePopRoute();
        await app.run(850);
        await app.go(FlowTab.home);
        await t.tap(
          find
              .descendant(
                of: find.byKey(const ValueKey('source-choice')),
                matching: find.text('网易云'),
              )
              .hitTestable(),
        );
        await app.run(950);
        expect(app.state.read(flowSourceProvider), FlowSource.music);
        expect(find.byKey(const ValueKey('spoken-home')), findsNothing);
        await app.close();
      },
    );
  }

  testWidgets(
    'the official player pauses music, minimises in place, and releases on new playback',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final music = app.state.read(playerControllerProvider.notifier);
      await music.playQueue(sampleTracks);
      await music.seek(const Duration(seconds: 34));
      await app.go(FlowTab.library);
      await t.tap(find.byKey(const ValueKey('ximalaya-web')));
      await app.run(850);
      await t.tap(find.byKey(const ValueKey('xm-login')));
      await app.run(1170);
      final session = app.state.read(spokenWindowProvider);
      expect(session.request, XmSite.login);
      expect(session.visible, true);
      expect(
        find.byKey(const ValueKey('player-sleeve')).hitTestable(),
        findsNothing,
        reason: 'the old portal must not intercept the official page',
      );
      expect(find.byKey(const ValueKey('player-sleeve')), findsNothing);
      expect(app.state.read(playerControllerProvider).isPlaying, false);
      expect(
        app.state.read(playerControllerProvider).currentTrack,
        sampleTracks.first,
      );
      expect(
        find.byKey(const ValueKey('xm-minimise')).hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('xm-minimise')));
      await app.run(980);
      expect(
        find.byKey(const ValueKey('xm-return')).hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('xm-return')));
      await app.run(900);
      expect(app.state.read(spokenWindowProvider).revision, session.revision);
      await t.binding.handlePopRoute();
      await app.run(900);
      expect(app.state.read(spokenWindowProvider).visible, false);
      await music.play();
      await app.run(870);
      expect(app.state.read(spokenWindowProvider).created, false);
      expect(app.state.read(playerControllerProvider).isPlaying, true);
      expect(
        find.byKey(const ValueKey('player-sleeve')).hitTestable(),
        findsOneWidget,
      );
      await app.close();
    },
  );

  testWidgets('a music detail stays in the music stack across a spoken visit', (
    t,
  ) async {
    final app = await FlowTestApp.open(t, platform: TargetPlatform.android);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final tile = find.text('深夜光学氛围精选').first;
    await t.tap(tile);
    await app.run(1000);
    final list = find.byKey(const ValueKey('detail_track_list'));
    expect(list, findsOneWidget);
    await app.go(FlowTab.explore);
    await app.state.read(flowSourceProvider.notifier).select(FlowSource.spoken);
    await app.run(1000);
    await app.go(FlowTab.home);
    expect(list, findsNothing);
    expect(find.byKey(const ValueKey('spoken-home')), findsOneWidget);
    await app.state.read(flowSourceProvider.notifier).select(FlowSource.music);
    await app.run(1000);
    expect(list, findsOneWidget);
    await FlowShell.back(FlowTab.home);
    await app.run(1100);
    await app.close();
  });

  testWidgets(
    'settings sends spoken queries only to the selected source on submit',
    (t) async {
      final catalog = _Catalog();
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
        client: catalog,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await app.state
          .read(flowSourceProvider.notifier)
          .select(FlowSource.spoken);
      await app.go(FlowTab.settings);
      await t.tap(
        find
            .byWidgetPredicate(
              (w) => w is GlyphIcon && w.glyph == Glyphs.search,
            )
            .hitTestable()
            .first,
      );
      await app.run(710);
      await t.enterText(find.byType(EditableText), '听书测试');
      await app.run(610);
      expect(catalog.requests, 0);
      expect(app.state.read(spokenWindowProvider).created, false);
      await t.tap(find.byKey(const ValueKey('send-spoken-search')));
      await app.run(650);
      expect(
        app.state.read(spokenWindowProvider).request,
        XmSite.search('听书测试'),
      );
      expect(catalog.requests, 0);
      await app.close();
    },
  );
}
