import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

class _Catalog extends FakeNeteaseClient {
  final queries = <String>[];
  int daily = 0;
  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async {
    queries.add(keyword);
    return SearchResultBundle(tracks: sampleTracks);
  }

  @override
  Future<List<Track>> fetchDailyRecommendedSongs() async {
    daily++;
    return sampleTracks;
  }
}

class _SpokenCatalog extends FakeXimalayaClient {
  final queries = <String>[];
  @override
  Future<SearchResultBundle> searchAdvanced(
    String keyword, {
    int limit = 30,
    int offset = 0,
    XimalayaSearchFilter filter = const XimalayaSearchFilter(),
  }) async {
    queries.add(keyword);
    return super.searchAdvanced(
      keyword,
      limit: limit,
      offset: offset,
      filter: filter,
    );
  }
}

Finder glyph(Glyph g) =>
    find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == g);

void main() {
  setUpAll(loadFonts);
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      'all four pages share aligned search and refresh on $platform',
      (t) async {
        final catalog = _Catalog();
        final spokenCatalog = _SpokenCatalog();
        final app = await FlowTestApp.open(
          t,
          platform: platform,
          client: catalog,
          ximalayaClient: spokenCatalog,
          size: platform == TargetPlatform.android
              ? FlowTestApp.phone
              : FlowTestApp.wide,
        );
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        Offset? anchor;
        for (final tab in FlowTab.values) {
          await app.go(tab);
          final search = glyph(Glyphs.search).hitTestable().first;
          final reload = glyph(AppGlyphs.refresh).hitTestable().first;
          expect(search, findsOneWidget);
          expect(reload, findsOneWidget);
          final a = t.getCenter(search);
          final b = t.getCenter(reload);
          expect(a.dy, closeTo(b.dy, .1));
          expect(a.dx, lessThan(b.dx));
          anchor ??= a;
          expect((a - anchor).distance, lessThan(.2));
          if (tab == FlowTab.home) {
            final count = catalog.daily;
            await t.tap(reload);
            await app.run(540);
            expect(catalog.daily, count + 1);
          }
          await t.tap(search);
          await app.run(790);
          expect(find.byType(EditableText), findsOneWidget);
          await t.enterText(find.byType(EditableText), '流光${tab.index}');
          await app.run(720);
          if (tab == FlowTab.ximalaya) {
            expect(spokenCatalog.queries.last, '流光${tab.index}');
          } else {
            expect(catalog.queries.last, '流光${tab.index}');
          }
          if (tab == FlowTab.home) {
            // Home search queries BOTH NetEase and Ximalaya in parallel!
            expect(spokenCatalog.queries.last, '流光${tab.index}');
          }
          expect(find.byKey(const ValueKey('explore_search')), findsOneWidget);
          await t.binding.handlePopRoute();
          await app.run(960);
          expect(find.byType(EditableText), findsNothing);
          expect(app.state.read(flowTabProvider), tab);
        }
        await app.close();
      },
    );
  }
}
