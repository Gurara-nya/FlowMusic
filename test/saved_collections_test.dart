import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/library/saved_collections.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/platform/platform_hub_pages.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  test(
    'a playlist and an album with the same ID survive restart and rapid undo',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer open() => ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      var state = open();
      final playlist = SavedCollection(
        id: 418,
        title: '同号歌单',
        subtitle: '三首',
        kind: CollectionKind.playlist,
      );
      final album = SavedCollection(
        id: 418,
        title: '同号专辑',
        subtitle: '两首',
        kind: CollectionKind.album,
      );
      final store = state.read(savedCollectionsProvider.notifier);
      await store.toggle(playlist);
      await store.toggle(album);
      expect(state.read(savedCollectionsProvider).map((entry) => entry.title), [
        '同号专辑',
        '同号歌单',
      ]);
      await Future.wait([
        store.toggle(playlist),
        store.toggle(playlist),
        store.toggle(playlist),
      ]);
      state.dispose();
      await prefs.reload();
      state = open();
      expect(state.read(savedCollectionsProvider).single.title, '同号专辑');
      state.dispose();
    },
  );
  testWidgets(
    'save a collection, reopen from library, remove without an account',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await t.tap(find.text(samplePlaylists.first.name).first);
      await app.run(890);
      final save = find.byKey(const ValueKey('save-collection'));
      expect(save, findsOneWidget);
      await t.tap(save);
      await app.run(680);
      expect(app.state.read(savedCollectionsProvider).single.id, 2001);
      await t.binding.handlePopRoute();
      await app.run(920);
      await app.go(FlowTab.netease);
      app.state
          .read(neteaseHubSectionProvider.notifier)
          .select(NeteaseHubSection.library);
      await app.run(720);
      final card = find.byKey(const ValueKey('saved-playlist-2001'));
      expect(card, findsOneWidget);
      await t.ensureVisible(card);
      await app.run(550);
      await t.tap(card);
      await app.run(1020);
      expect(find.byKey(const ValueKey('detail_track_list')), findsOneWidget);
      await t.tap(save);
      await app.run(570);
      await t.binding.handlePopRoute();
      await app.run(1000);
      expect(app.state.read(savedCollectionsProvider), isEmpty);
      expect(card, findsNothing);
      expect(t.takeException(), isNull);
      await app.close();
    },
  );
}
