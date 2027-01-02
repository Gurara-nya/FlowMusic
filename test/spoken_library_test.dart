import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/library/saved_collections.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/listening_progress.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/features/platform/platform_hub_pages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'platform hubs isolate NetEase and Ximalaya libraries, support login sheet and two-way cloud subscription sync',
    (t) async {
      final xm = FakeXimalayaClient(
        initialCookie: '1&_token=7788&valid_session',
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

      final player = app.state.read(playerControllerProvider.notifier);
      await player.toggleLike(sampleTracks.first);
      await player.toggleLike(sampleSpokenTracks.first);

      // 1. NetEase Hub -> 我的音乐库 shows only NetEase likes & account
      await app.go(FlowTab.netease);
      app.state
          .read(neteaseHubSectionProvider.notifier)
          .select(NeteaseHubSection.library);
      await app.run(820);
      expect(find.text('我喜欢的音乐'), findsOneWidget);
      expect(find.text(' 首歌曲'), findsOneWidget);
      expect(
        app.state
            .read(playerControllerProvider)
            .likedFor(MusicPlatformId.netease)
            .length,
        1,
      );
      expect(find.text('流光听书人'), findsNothing);

      // 2. Ximalaya Hub -> 订阅与历史 shows Ximalaya account, VIP badge, likes & cloud 我的订阅
      await app.go(FlowTab.ximalaya);
      app.state
          .read(ximalayaHubSectionProvider.notifier)
          .select(XimalayaHubSection.library);
      await app.run(860);
      expect(find.text('流光听书人'), findsOneWidget);
      expect(find.text('VIP 会员'), findsOneWidget);
      expect(find.text('我喜欢的声音'), findsOneWidget);
      expect(find.text(' 集节目'), findsOneWidget);
      expect(
        app.state
            .read(playerControllerProvider)
            .likedFor(MusicPlatformId.ximalaya)
            .length,
        1,
      );
      expect(find.text('我的订阅 (1)'), findsOneWidget);
      expect(find.text('晚间历史漫谈'), findsWidgets);

      // 3. Open multi-page Ximalaya album on Ximalaya Featured -> verify range pills, sort toggle, resume button & cloud subscribe sync
      app.state
          .read(listeningProgressProvider.notifier)
          .recordProgress(
            const Track(
              id: 9001002,
              name: '第 2 集 · 星海航程',
              artists: [ArtistRef(id: 81, name: '有声剧场')],
              album: AlbumRef(
                id: 9001,
                name: '深空纪元有声剧',
                platform: MusicPlatformId.ximalaya,
              ),
              durationMs: 1800000,
              platform: MusicPlatformId.ximalaya,
              orderNo: 2,
            ),
            position: const Duration(minutes: 8, seconds: 15),
            duration: const Duration(minutes: 30),
            immediateSave: true,
          );

      app.state
          .read(ximalayaHubSectionProvider.notifier)
          .select(XimalayaHubSection.featured);
      await app.run(820);
      await t.tap(find.text('深空纪元有声剧').first);
      await app.run(900);

      expect(find.text('选集 · 共 75 集'), findsOneWidget);
      expect(find.text('1-30'), findsOneWidget);
      expect(find.text('31-60'), findsOneWidget);
      expect(find.text('61-75'), findsOneWidget);
      expect(find.textContaining('继续播放 · 第2集 08:15'), findsOneWidget);

      // Toggle ascending -> descending
      await t.tap(find.byKey(const ValueKey('xm-episode-sort')));
      await app.run(650);
      expect(find.text('倒序'), findsOneWidget);
      expect(find.text('第 75 集 · 星海航程'), findsOneWidget);

      // Bookmark star syncs subscription to Ximalaya cloud AND local SavedCollections
      expect(xm.cloudSubscribedIds.contains(9001), isFalse);
      await t.tap(find.byKey(const ValueKey('save-collection')));
      await app.run(500);
      expect(xm.cloudSubscribedIds.contains(9001), isTrue);
      expect(
        app.state
            .read(savedCollectionsProvider)
            .any((c) => c.platform == MusicPlatformId.ximalaya && c.id == 9001),
        isTrue,
      );

      await app.close();
    },
  );
}
