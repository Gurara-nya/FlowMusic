import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/providers/ximalaya_client.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

Future<void> _scrollIntoView(
  WidgetTester t,
  FlowTestApp app,
  Finder target,
  Finder scrollView, {
  double step = -260,
}) async {
  for (var i = 0; i < 16; i++) {
    if (target.evaluate().isNotEmpty) {
      final y = t.getCenter(target.first).dy;
      if (y >= 120 && y <= 660) return;
      final adjust = y < 120 ? 180.0 : -180.0;
      await t.drag(scrollView, Offset(0, adjust));
      await app.run(300);
      continue;
    }
    await t.drag(scrollView, Offset(0, step));
    await app.run(300);
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'switching across Home, NetEase and Ximalaya tabs preserves independent stacks and never interrupts playback',
    (t) async {
      final app = await FlowTestApp.open(t);
      final player = app.state.read(playerControllerProvider.notifier);
      await player.playQueue(sampleTracks);
      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);

      // Open a NetEase collection detail on Home tab
      await t.tap(find.text(samplePlaylists.first.name).first);
      await app.run(820);
      expect(FlowShell.isStacked(FlowTab.home), isTrue);
      app.forget();

      // Switch to dedicated Ximalaya tab: playback continues & Ximalaya Featured renders shelves
      await app.go(FlowTab.ximalaya);
      app.expectSmooth('switch to dedicated Ximalaya tab');

      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);
      expect(
        app.state.read(playerControllerProvider).currentTrack?.platform,
        MusicPlatformId.netease,
      );
      expect(FlowShell.isStacked(FlowTab.ximalaya), isFalse);
      expect(find.text('热门专辑'), findsOneWidget);
      expect(find.text('喜马拉雅排行榜'), findsOneWidget);
      expect(find.text(sampleSpokenAlbums.first.name), findsWidgets);

      // Switch Ximalaya sub-tab to 分类找书 and test real-time search
      app.forget();
      await t.tap(find.text('分类找书'));
      await app.run(760);
      app.expectSmooth('switch Ximalaya hub to bookFinder');
      expect(find.text('有声书'), findsOneWidget);
      expect(find.text('相声评书'), findsOneWidget);

      await t.tap(
        find
            .byWidgetPredicate(
              (w) => w is GlyphIcon && w.glyph == Glyphs.search,
            )
            .hitTestable()
            .first,
      );
      await app.run(600);
      await t.enterText(find.byType(EditableText).first, '深空');
      await app.run(950);

      expect(find.textContaining('专辑 (2)'), findsOneWidget);
      expect(find.textContaining('声音 (3)'), findsOneWidget);
      expect(find.textContaining('主播 (1)'), findsOneWidget);
      expect(find.text('深空广播剧'), findsOneWidget);
      expect(find.text('深空纪元有声剧'), findsWidgets);

      // Switch to 主播 tab smoothly
      app.forget();
      await t.tap(find.textContaining('主播 (1)'));
      await app.run(720);
      app.expectSmooth('switch search to Ximalaya anchor tab');
      expect(find.text('有声剧场'), findsWidgets);

      // Close search
      await t.tap(find.text('返回'));
      await app.run(780);

      // Switch back to Home tab -> previous NetEase detail stack is still intact!
      await app.go(FlowTab.home);
      expect(FlowShell.isStacked(FlowTab.home), isTrue);

      // Switch back to Ximalaya Featured -> open album detail -> test smooth intro expansion & AnchorDetailPage
      await app.go(FlowTab.ximalaya);
      await t.tap(find.text('精选榜单'));
      await app.run(760);
      await t.tap(find.text(sampleSpokenAlbums.first.name).first);
      await app.run(860);
      expect(find.text('展开完整简介'), findsOneWidget);

      app.forget();
      await t.tap(find.text('展开完整简介'));
      await app.run(700);
      app.expectSmooth('expand long Ximalaya album introduction');
      expect(find.text('收起简介'), findsOneWidget);

      app.forget();
      await t.tap(find.byKey(const ValueKey('detail-anchor-capsule')));
      await app.run(860);
      app.expectSmooth('open native AnchorDetailPage from album detail');
      expect(find.textContaining('最新声音 (3)'), findsOneWidget);

      await app.close();
    },
  );

  testWidgets(
    'Home continue listening, Ximalaya Featured multi-channel shelves, Book Finder facets & filtered search work smoothly',
    (t) async {
      final xm = FakeXimalayaClient(
        initialCookie: '1&_token=7788&valid_session',
        cloudHistory: const [
          XimalayaCloudHistoryEntry(
            trackId: 88001,
            albumId: 9001,
            trackTitle: '第 12 集 · 红岸电波',
            albumTitle: '深空纪元有声剧',
            anchorName: '有声剧场',
            durationSec: 1800,
            breakSecond: 750,
            updatedAtMs: 1700005000000,
            periodGroup: 'today',
            orderNo: 12,
          ),
        ],
      );
      final app = await FlowTestApp.open(
        t,
        ximalayaClient: xm,
        extraPrefs: {
          'flow_ximalaya_cookie': '1&_token=7788&valid_session',
          'flow_ximalaya_profile':
              '{"uid":7788,"nickname":"流光听书人","isVip":true}',
        },
      );

      // 1. Unified Home immediately surfaces Ximalaya Continue Listening without switching tabs!
      expect(find.text('喜马拉雅 · 继续收听'), findsOneWidget);
      expect(find.text('第 12 集 · 红岸电波'), findsWidgets);
      expect(find.textContaining('已听 12:30'), findsWidgets);

      // 2. Switch to Ximalaya Hub -> 精选榜单 -> verify 换一批, rank categories & curated channels
      await app.go(FlowTab.ximalaya);
      app.forget();
      await t.tap(find.byKey(const ValueKey('xm-guess-next')));
      await app.run(720);
      app.expectSmooth('rotate Guess You Like batch on Ximalaya Featured');
      expect(find.text('群星往事多人剧'), findsWidgets);

      final featuredScroll = find
          .byKey(const ValueKey('featured_shelves_ximalaya'))
          .last;
      await _scrollIntoView(
        t,
        app,
        find.byKey(const ValueKey('xm-rank-cat-youshengshu')),
        featuredScroll,
      );
      await app.run(300);
      app.forget();
      await t.tap(find.byKey(const ValueKey('xm-rank-cat-youshengshu')));
      await app.run(720);
      app.expectSmooth('switch Ximalaya rank channel board');

      await _scrollIntoView(t, app, find.text('有声书精选'), featuredScroll);
      expect(find.text('有声书精选'), findsOneWidget);

      // 3. Switch sub-tab to 订阅与历史 -> verify cloud play history surfaces with period badge & breakpoint
      await t.tap(find.text('订阅与历史'));
      await app.run(820);
      final libraryScroll = find.byKey(const ValueKey('library_standard')).last;
      await _scrollIntoView(
        t,
        app,
        find.byKey(const ValueKey('xm-history-88001')),
        libraryScroll,
      );
      expect(find.text('云端与本机收听历史 (1)'), findsOneWidget);
      expect(find.text('云端 · 今天'), findsOneWidget);
      expect(find.text('第 12 集 · 红岸电波'), findsWidgets);

      await t.tap(find.byKey(const ValueKey('xm-history-88001')));
      await app.run(500);
      expect(app.state.read(playerControllerProvider).currentTrack?.id, 88001);

      // 4. Switch sub-tab to 分类找书 -> test 2-level subcategories, facets & pagination
      await t.tap(find.text('分类找书'));
      await app.run(820);
      app.forget();
      await t.tap(find.byKey(const ValueKey('cat-有声书')));
      await app.run(820);
      app.expectSmooth('expand Ximalaya book-finder filter panel');

      expect(find.text('有声书 热门搜索'), findsOneWidget);
      expect(find.text('诡秘之主'), findsOneWidget);
      expect(find.text('全部题材'), findsOneWidget);
      expect(find.text('是否完本'), findsOneWidget);
      expect(find.text('是否付费'), findsOneWidget);
      expect(find.text('播讲形式'), findsOneWidget);

      final exploreScroll = find.byKey(const ValueKey('explore_browse')).last;
      await t.drag(exploreScroll, const Offset(0, -240));
      await app.run(500);
      final loadMoreBtn = find.byKey(const ValueKey('xm-browse-load-more'));
      if (find.text('第二页精选有声书').evaluate().isEmpty &&
          loadMoreBtn.evaluate().isNotEmpty) {
        await t.tap(loadMoreBtn);
        await app.run(600);
      }
      expect(find.text('第二页精选有声书'), findsOneWidget);

      await _scrollIntoView(
        t,
        app,
        find.byKey(const ValueKey('xm-meta-131_2560')),
        exploreScroll,
        step: 260,
      );
      await app.run(300);
      app.forget();
      await t.tap(find.byKey(const ValueKey('xm-meta-131_2560')));
      await app.run(1000);
      app.expectSmooth('toggle finished book-finder facet');
      expect(find.text('深空纪元有声剧'), findsNothing);
      expect(find.text('晚间历史漫谈'), findsOneWidget);

      // 5. Test filtered search (仅看免费)
      await t.tap(
        find
            .byWidgetPredicate(
              (w) => w is GlyphIcon && w.glyph == Glyphs.search,
            )
            .hitTestable()
            .first,
      );
      await app.run(600);
      await t.enterText(find.byType(EditableText).first, '历史');
      await app.run(750);
      expect(find.textContaining('专辑 (2)'), findsOneWidget);

      app.forget();
      await t.tap(find.byKey(const ValueKey('xm-search-free')));
      await app.run(1000);
      app.expectSmooth('toggle free-only search filter');
      expect(find.textContaining('专辑 (1)'), findsOneWidget);

      // 6. Open album detail -> scroll down to verify "相似好书推荐" shelf renders
      await t.tap(find.text('晚间历史漫谈').first);
      await app.run(860);
      await _scrollIntoView(
        t,
        app,
        find.text('相似好书推荐'),
        find.byKey(const ValueKey('detail_track_list')).last,
        step: -520,
      );
      expect(find.text('相似好书推荐'), findsOneWidget);
      expect(find.text('群星往事多人剧'), findsWidgets);

      await app.close();
    },
  );
}
