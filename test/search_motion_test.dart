import 'dart:async';

import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/platform/platform_hub_pages.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

class _SearchClient extends FakeNeteaseClient {
  final requests = <Completer<SearchResultBundle>>[];
  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) {
    requests.add(Completer<SearchResultBundle>());
    return requests.last.future;
  }
}

void main() {
  setUpAll(loadFonts);
  testWidgets(
    'small-screen search keeps the last rows through A → B → A and returns to its categories',
    (t) async {
      final client = _SearchClient();
      final app = await FlowTestApp.open(
        t,
        size: const Size(340, 680),
        platform: TargetPlatform.android,
        client: client,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await app.state.read(appSettingsProvider.notifier).setTextScale(1.35);
      await app.run(650);
      await app.go(FlowTab.netease);
      app.state
          .read(neteaseHubSectionProvider.notifier)
          .select(NeteaseHubSection.categories);
      await app.run(720);
      app.forget();
      final search = find.byWidgetPredicate(
        (w) => w is GlyphIcon && w.glyph == Glyphs.search,
      );
      await t.tap(search.first);
      await app.run(830);
      expect(find.byType(EditableText), findsOneWidget);
      app.expectSmooth('open search field');
      Future<void> query(String text) async {
        await t.enterText(find.byType(EditableText), text);
        await app.run(310);
      }

      await query('A');
      client.requests.single.complete(
        SearchResultBundle(tracks: sampleTracks.sublist(2)),
      );
      await app.run(580);
      expect(find.text('子夜回响'), findsOneWidget);
      await query('B');
      expect(find.text('子夜回响'), findsOneWidget);
      await query('A');
      expect(client.requests.length, 3);
      client.requests.last.complete(
        SearchResultBundle(tracks: [sampleTracks.last]),
      );
      await app.run(560);
      client.requests[1].complete(
        SearchResultBundle(tracks: [sampleTracks[3]]),
      );
      await app.run(650);
      expect(find.text('无尽地平线'), findsOneWidget);
      expect(find.text('晨雾漫游'), findsNothing);
      app.forget();
      await t.tap(find.text('返回'));
      await app.run(880);
      expect(find.text('热门搜索'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      app.expectSmooth('return to categories');
      for (final delay in [64, 172, 316]) {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyF);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await app.run(delay);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await app.run(98);
      }
      await app.run(960);
      expect(find.byType(EditableText), findsNothing);
      app.expectSmooth('rapidly reverse search');
      await app.close();
    },
  );
}
