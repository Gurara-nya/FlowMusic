import 'dart:async';

import 'package:flowmusic/core/spoken/catalog.dart';
import 'package:flowmusic/core/spoken/ximalaya_site.dart';
import 'package:flowmusic/features/spoken/catalog_panel.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  final results = SpokenCatalog(
    kind: CatalogKind.search,
    title: '深夜短篇故事',
    entries: [
      for (int i = 1; i <= 8; i++)
        SpokenEntry(
          page: SpokenRef(SpokenKind.album, i),
          title: '第 $i 张专辑 · 一段完整的虚构有声故事，给正在散步的你',
          subtitle: '流光播客第一季',
        ),
      for (int i = 1; i <= 6; i++)
        SpokenEntry(
          page: SpokenRef(SpokenKind.episode, i),
          title: '第 $i 集',
          canPlay: true,
        ),
    ],
  );
  for (final size in [
    const Size(320, 568),
    const Size(812, 375),
    const Size(1280, 828),
  ]) {
    testWidgets(
      'catalog grid and episode controls keep their targets at $size',
      (t) async {
        final app = await FlowTestApp.open(
          t,
          size: size,
          platform: TargetPlatform.android,
          withInitialTrack: false,
        );
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        SpokenRef? selected, played;
        final page = CatalogPanel(
          catalog: results,
          onOpen: (item) => selected = item.page,
          onPlay: (item) => played = item?.page,
          onPage: (_) {},
          onWeb: () {},
        );
        final nav = rootNavigatorKey.currentState!;
        unawaited(
          nav.push(
            PageRouteBuilder<void>(
              pageBuilder: (context, _, _) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.35)),
                child: page,
              ),
            ),
          ),
        );
        await app.run(670);
        final album = find.byKey(const ValueKey('album-1'));
        expect(album.hitTestable(), findsOneWidget);
        await t.tap(album);
        await app.run(440);
        expect(selected, const SpokenRef(SpokenKind.album, 1));
        final pos = t
            .stateList<ScrollableState>(
              find.descendant(
                of: find.byType(CatalogPanel),
                matching: find.byType(Scrollable),
              ),
            )
            .firstWhere((s) => s.position.axis == Axis.vertical)
            .position;
        pos.jumpTo(pos.maxScrollExtent);
        await app.run(270);
        await t.tap(find.text('第 6 集'));
        expect(played, const SpokenRef(SpokenKind.episode, 6));
        nav.pop();
        await app.close();
      },
    );
  }
}
