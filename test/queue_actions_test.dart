import 'dart:convert';

import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  testWidgets(
    'moving an earlier song next cannot shift the live track or its time',
    (t) async {
      final app = await FlowTestApp.open(t, size: FlowTestApp.phone);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final player = app.state.read(playerControllerProvider.notifier);
      PlaybackState read() => app.state.read(playerControllerProvider);
      await player.playQueue(sampleTracks, initialIndex: 3, shuffle: true);
      await player.pause();
      await player.seek(const Duration(milliseconds: 56987));
      final epoch = player.timeline.epoch;
      expect(player.enqueue(sampleTracks[0], next: true), isTrue);
      expect(read().queue[read().currentIndex + 1], sampleTracks[0]);
      expect(read().queue[read().currentIndex], sampleTracks[3]);
      expect(read().queue.toSet(), sampleTracks.toSet());
      expect(read().isPlaying, isFalse);
      expect(player.timeline.value, 56987);
      expect(player.timeline.epoch, epoch);
      expect(
        player.removeQueued(read().currentIndex, sampleTracks[3]),
        isFalse,
      );
      expect(player.removeQueued(0, sampleTracks[5]), isFalse);
      expect(player.removeQueued(0, sampleTracks[1]), isTrue);
      await player.next();
      expect(read().currentTrack, sampleTracks[0]);
      expect(player.enqueue(sampleTracks[0]), isFalse);
      expect(player.enqueue(sampleTracks[1]), isTrue);
      expect(read().queue.last, sampleTracks[1]);
      await app.close();
    },
  );
  testWidgets('long press shows queue actions without starting playback', (
    t,
  ) async {
    final app = await FlowTestApp.open(
      t,
      size: const Size(416, 985),
      withInitialTrack: false,
      platform: TargetPlatform.android,
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await t.longPress(find.text(sampleTracks.first.name).first);
    await app.run(810);
    expect(find.text('加入播放队列'), findsOneWidget);
    expect(app.state.read(playerControllerProvider).hasTrack, isFalse);
    await t.tap(find.text('加入播放队列'));
    await app.run(860);
    final state = app.state.read(playerControllerProvider);
    expect(state.currentTrack, sampleTracks.first);
    expect(state.isPlaying, isFalse);
    expect(state.queue, isA<List<Track>>());
    expect(state.queue, hasLength(1));
    await app.close();
  });

  testWidgets(
    'refresh reads local likes and history without changing the player',
    (t) async {
      final app = await FlowTestApp.open(t, size: FlowTestApp.phone);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final player = app.state.read(playerControllerProvider.notifier);
      final prefs = app.state.read(sharedPreferencesProvider);
      await player.playQueue(sampleTracks, initialIndex: 3);
      await player.pause();
      await player.seek(const Duration(seconds: 23));
      final original = app.state.read(playerControllerProvider);
      await prefs.setString(
        'flow_local_liked_tracks_v1',
        jsonEncode([sampleTracks.last.toJson()]),
      );
      await prefs.remove('flow_local_recent_tracks_v1');
      await player.reloadLocalLibrary();
      final changed = app.state.read(playerControllerProvider);
      expect(changed.likedTracks.single.id, sampleTracks.last.id);
      expect(changed.recentTracks, isEmpty);
      expect(changed.queue, same(original.queue));
      expect(changed.currentIndex, 3);
      expect(changed.isPlaying, isFalse);
      expect(player.timeline.value, 23000);
      final refresh = player.reloadLocalLibrary();
      await player.toggleLike(sampleTracks.first);
      await refresh;
      expect(
        app.state.read(playerControllerProvider).likedTracks.first.id,
        sampleTracks.first.id,
      );
      await app.close();
    },
  );
}
