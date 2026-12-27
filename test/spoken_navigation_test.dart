import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/spoken/source.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'switching top source mounts unified UI pages smoothly, preserves separate stacks and never interrupts playback',
    (t) async {
      final app = await FlowTestApp.open(t);
      final player = app.state.read(playerControllerProvider.notifier);
      await player.playQueue(sampleTracks);
      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);

      // Open a NetEase collection detail on Home tab
      await t.tap(find.text(samplePlaylists.first.name).first);
      await app.run(820);
      expect(FlowShell.isStacked(FlowTab.home, FlowSource.music), isTrue);
      app.forget();

      // Switch top source to Ximalaya: playback continues & Ximalaya Home renders unified shelves
      await app.state.read(flowSourceProvider.notifier).select(FlowSource.spoken);
      await app.run(860);
      app.expectSmooth('switch source to Ximalaya');

      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);
      expect(
        app.state.read(playerControllerProvider).currentTrack?.platform,
        MusicPlatformId.netease,
      );
      expect(FlowShell.isStacked(FlowTab.home, FlowSource.spoken), isFalse);
      expect(find.text('热门专辑'), findsOneWidget);
      expect(find.text('喜马拉雅排行榜'), findsOneWidget);
      expect(find.text(sampleSpokenAlbums.first.name), findsWidgets);

      // Open Ximalaya Explore tab and test real-time search -> dual tabs with 专辑 default
      await app.go(FlowTab.explore);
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
      await app.run(750);

      expect(find.textContaining('专辑 (2)'), findsOneWidget);
      expect(find.textContaining('声音 (3)'), findsOneWidget);
      expect(find.textContaining('主播 (1)'), findsOneWidget);
      expect(find.text('深空广播剧'), findsOneWidget);
      expect(find.text('深空纪元有声剧'), findsWidgets);

      // Switch to 主播 tab smoothly and open AnchorDetailPage
      app.forget();
      await t.tap(find.textContaining('主播 (1)'));
      await app.run(720);
      app.expectSmooth('switch search to Ximalaya anchor tab');
      expect(find.text('有声剧场'), findsWidgets);

      // Switch back to NetEase on Home tab -> previous NetEase detail stack is still intact!
      await app.go(FlowTab.home);
      await app.state.read(flowSourceProvider.notifier).select(FlowSource.music);
      await app.run(860);
      expect(FlowShell.isStacked(FlowTab.home, FlowSource.music), isTrue);

      // Switch to Ximalaya Home -> open album detail -> test smooth intro expansion & AnchorDetailPage
      await app.state.read(flowSourceProvider.notifier).select(FlowSource.spoken);
      await app.run(860);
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
}
