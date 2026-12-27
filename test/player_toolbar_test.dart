import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

class _Content extends FakeNeteaseClient {
  int lyrics = 0;
  @override
  Future<ParsedLyrics> fetchLyrics(Track track, {bool preferAmllTtml = true}) {
    lyrics++;
    return super.fetchLyrics(track, preferAmllTtml: preferAmllTtml);
  }
}

void main() {
  setUpAll(loadFonts);
  for (final screen in [
    const Size(320, 568),
    FlowTestApp.phone,
    const Size(568, 320),
    const Size(800, 1280),
    FlowTestApp.wide,
  ]) {
    testWidgets('search and refresh stay clear of player controls at $screen', (
      t,
    ) async {
      final client = _Content();
      final app = await FlowTestApp.open(
        t,
        platform: TargetPlatform.android,
        size: screen,
        client: client,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = app.state.read(playerControllerProvider.notifier);
      await controller.playQueue(sampleTracks);
      await controller.pause();
      await controller.seek(const Duration(milliseconds: 41200));
      await app.run(790);
      Finder target(String key) => find.byKey(ValueKey('player-$key'));
      await t.tap(target('sleeve'));
      await app.run(1090);
      final actions = target('tools');
      expect(actions, findsOneWidget);
      void aligned() {
        final rect = t.getRect(actions);
        for (final name in [
          'sleeve',
          'quality',
          'caption',
          'wide-modes',
          'close',
          'progress',
        ]) {
          final node = target(name);
          if (node.evaluate().isNotEmpty) {
            expect(
              rect.deflate(1).overlaps(t.getRect(node)),
              isFalse,
              reason: 'tools vs $name',
            );
          }
        }
      }

      aligned();
      if (find.text('封面').evaluate().isNotEmpty) {
        await t.tap(find.text('歌词'));
        await app.run(900);
        aligned();
      }
      final refresh = find.descendant(
        of: actions,
        matching: find.byWidgetPredicate(
          (w) => w is GlyphIcon && w.glyph == AppGlyphs.refresh,
        ),
      );
      final search = find.descendant(
        of: actions,
        matching: find.byWidgetPredicate(
          (w) => w is GlyphIcon && w.glyph == Glyphs.search,
        ),
      );
      final before = client.lyrics;
      await t.tap(refresh.first);
      await app.run(450);
      expect(client.lyrics, before + 1);
      expect(controller.timeline.value, 41200);
      await t.tap(search.first);
      await app.run(1100);
      expect(find.byType(EditableText), findsOneWidget);
      expect(rootNavigatorKey.currentState!.canPop(), isTrue);
      expect(actions.hitTestable(), findsNothing);
      expect(app.state.read(playerControllerProvider).isPlaying, isFalse);
      expect(find.byType(NowPlayingPage, skipOffstage: false), findsOneWidget);
      await app.close();
    });
  }
}
