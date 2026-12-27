import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart' as system;
import 'package:audio_session/audio_session.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/player/system_playback.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/core/spoken/site_reader.dart';
import 'package:flowmusic/core/spoken/transport.dart';
import 'package:flowmusic/core/spoken/ximalaya_site.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

class _Loading extends FakeNeteaseClient {
  final wait = Completer<void>();
  @override
  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  }) async {
    await wait.future;
    return super.resolveStream(track, preferredQuality: preferredQuality);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer root;
  late PlayerController player;
  late SystemPlayback handler;
  PlaybackState app() => root.read(playerControllerProvider);
  system.PlaybackState os() => handler.playbackState.value;

  Future<void> initialize({
    FakeNeteaseClient? client,
    Future<Uri?> Function(Track)? artwork,
  }) async {
    SharedPreferences.setMockInitialValues({
      'flow_local_recent_tracks_v1': jsonEncode([
        for (final t in sampleTracks) t.toJson(),
      ]),
    });
    final prefs = await SharedPreferences.getInstance();
    root = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        neteaseClientProvider.overrideWithValue(client ?? FakeNeteaseClient()),
        audioEngineEnabledProvider.overrideWithValue(false),
      ],
    );
    player = root.read(playerControllerProvider.notifier);
    handler = SystemPlayback(
      root,
      artwork: artwork ?? (_) => Future.value(null),
    );
    addTearDown(() {
      handler.dispose();
      root.dispose();
    });
  }

  testWidgets('a spoken session owns the media keys until it exits', (t) async {
    await initialize();
    await player.playQueue(sampleTracks);
    await player.pause();
    final original = app().currentTrack;
    final commands = <SiteAction>[];
    int head = 14;
    bool playing = true;
    final spoken = root.read(spokenTransportProvider);
    spoken.attach((command, {SpokenRef? episode, int? seconds}) async {
      if (command == SiteAction.status) {
        return {
          'title': '科学随声听',
          'key': 'sound/801',
          'position': head * 1000,
          'duration': 273000,
          'ready': true,
          'playing': playing,
          'seek': true,
          'previous': true,
          'next': true,
        };
      }
      commands.add(command);
      if (command == SiteAction.pause) playing = false;
      if (command == SiteAction.play) playing = true;
      if (command == SiteAction.seek) head = seconds!;
      return {'ok': true};
    }, showSite: () => fail('should not require site'));
    Future<void> report() async {
      await t.pump(const Duration(milliseconds: 235));
      await t.pump();
    }

    await report();
    expect(handler.mediaItem.value?.id, 'ximalaya:801');
    expect(handler.mediaItem.value?.title, '科学随声听');
    expect(os().playing, true);
    expect(handler.queue.value.single.title, '科学随声听');
    await handler.pause();
    await report();
    expect(os().playing, false);
    await handler.seek(const Duration(seconds: 45));
    await report();
    expect(os().updatePosition.inSeconds, 45);
    await handler.play();
    await report();
    await handler.skipToNext();
    await handler.skipToPrevious();
    expect(commands, [
      SiteAction.pause,
      SiteAction.seek,
      SiteAction.play,
      SiteAction.next,
      SiteAction.previous,
    ]);
    expect(app().currentTrack, original);
    expect(app().isPlaying, false);
    spoken.detach();
    await t.pump();
    expect(handler.mediaItem.value?.title, original?.name);
    expect(os().playing, false);
  });

  testWidgets(
    'cold history is silent, notification mirrors the one app player and never reveals a stream URL',
    (t) async {
      await initialize();
      expect(os().processingState, system.AudioProcessingState.idle);
      expect(handler.mediaItem.value, isNull);
      expect(handler.queue.value, isEmpty);
      await handler.play();
      await handler.play();
      expect(app().isPlaying, isTrue);
      expect(os().playing, isTrue);
      expect(os().queueIndex, 0);
      expect(handler.mediaItem.value!.title, app().currentTrack!.name);
      expect(handler.mediaItem.value!.artist, app().currentTrack!.artistNames);
      expect(handler.mediaItem.value!.duration, app().duration);
      expect(handler.mediaItem.value!.extras, isNull);
      expect(
        handler.queue.value.every(
          (m) => !m.id.contains('://') && m.extras == null,
        ),
        isTrue,
      );
      expect(os().systemActions, contains(system.MediaAction.seek));
      expect(os().androidCompactActionIndices, [0, 1, 2]);
      expect(os().controls.take(3).map((c) => c.action), [
        system.MediaAction.skipToPrevious,
        system.MediaAction.pause,
        system.MediaAction.skipToNext,
      ]);
      await handler.pause();
      await handler.pause();
      await handler.seek(const Duration(seconds: 77));
      expect(os().playing, isFalse);
      expect(os().updatePosition, const Duration(seconds: 77));
      expect(app().position, const Duration(seconds: 77));
      await handler.rewind();
      expect(app().position, const Duration(seconds: 67));
      await handler.fastForward();
      expect(app().position, const Duration(seconds: 77));
      await handler.click();
      expect(app().isPlaying, isTrue);
      await handler.skipToNext();
      expect(app().currentTrack!.id, sampleTracks[1].id);
      await handler.skipToPrevious();
      expect(app().currentTrack!.id, sampleTracks[0].id);
      await handler.skipToQueueItem(3);
      expect(os().queueIndex, 3);
      await handler.setShuffleMode(system.AudioServiceShuffleMode.all);
      expect(app().repeatMode, PlaybackRepeatMode.shuffle);
      await handler.setRepeatMode(system.AudioServiceRepeatMode.one);
      expect(app().repeatMode, PlaybackRepeatMode.repeatOne);
      await handler.onTaskRemoved();
      expect(os().playing, isTrue);
      await handler.pause();
      await handler.onTaskRemoved();
      expect(os().processingState, system.AudioProcessingState.idle);
      expect(app().streamInfo, isNull);
      expect(app().currentTrack!.id, sampleTracks[3].id);
      await handler.play();
      expect(os().playing, isTrue);
      await handler.stop();
      expect(os().processingState, system.AudioProcessingState.idle);
    },
  );

  testWidgets(
    'loading honours pause and stop even when the stream resolves later',
    (t) async {
      final api = _Loading();
      await initialize(client: api);
      final started = handler.play();
      expect(os().processingState, system.AudioProcessingState.loading);
      expect(os().playing, isTrue);
      await handler.pause();
      expect(os().playing, isFalse);
      await handler.play();
      expect(os().playing, isTrue);
      await handler.stop();
      api.wait.complete();
      await started;
      await t.pump();
      expect(os().processingState, system.AudioProcessingState.idle);
      expect(app().isPlaying, isFalse);
      expect(app().streamInfo, isNull);
      expect(app().isLoading, isFalse);
    },
  );
  testWidgets(
    'late cover cannot replace the next item or revive a stopped session',
    (t) async {
      final covers = <int, Completer<Uri?>>{};
      await initialize(
        artwork: (track) => (covers[track.id] ??= Completer<Uri?>()).future,
      );
      await player.playQueue(sampleTracks);
      await player.next();
      covers[102]!.complete(Uri.parse('file:///two.png'));
      await t.pump();
      covers[101]!.complete(Uri.parse('file:///old.png'));
      await t.pump();
      expect(handler.mediaItem.value!.artUri.toString(), 'file:///two.png');
      await player.next();
      await handler.stop();
      covers[103]!.complete(Uri.parse('file:///three.png'));
      await t.pump();
      expect(handler.mediaItem.value, isNull);
      expect(os().processingState, system.AudioProcessingState.idle);
    },
  );

  testWidgets(
    'resume only a temporary interruption, never after unplug, stop or manual pause',
    (t) async {
      await initialize();
      final begin = AudioInterruptionEvent(true, AudioInterruptionType.pause);
      final end = AudioInterruptionEvent(false, AudioInterruptionType.pause);
      await handler.play();
      await handler.interrupt(begin);
      expect(app().isPlaying, isFalse);
      await handler.interrupt(end);
      expect(app().isPlaying, isTrue);
      await handler.interrupt(begin);
      await handler.pause();
      await handler.interrupt(end);
      expect(os().playing, isFalse);
      await handler.play();
      await handler.interrupt(begin);
      await handler.unplug();
      await handler.interrupt(end);
      expect(os().playing, isFalse);
      await handler.play();
      await handler.interrupt(
        AudioInterruptionEvent(true, AudioInterruptionType.unknown),
      );
      await handler.interrupt(end);
      expect(os().playing, isFalse);
      await handler.play();
      await handler.interrupt(begin);
      await handler.stop();
      await handler.interrupt(end);
      expect(os().processingState, system.AudioProcessingState.idle);
    },
  );
  testWidgets(
    'refreshed metadata with the same song id replaces the media card',
    (t) async {
      await initialize();
      await handler.play();
      final previous = app().currentTrack!;
      final changed = Track(
        id: previous.id,
        name: '补充了标题',
        artists: previous.artists,
        album: const AlbumRef(id: 91, name: '更新后的专辑'),
        durationMs: previous.durationMs,
      );
      await player.playQueue([changed]);
      await t.pump();
      expect(handler.mediaItem.value!.title, changed.name);
      expect(handler.mediaItem.value!.album, changed.album.name);
      expect(handler.queue.value.single.title, changed.name);
    },
  );

  testWidgets(
    'a large library keeps a bounded system queue with the correct absolute skip index',
    (t) async {
      await initialize();
      await player.playQueue([
        for (int i = 0; i < 180; i++) ...sampleTracks,
      ], initialIndex: 590);
      expect(handler.queue.value.length, lessThan(125));
      final localIndex = os().queueIndex!;
      expect(handler.queue.value[localIndex].title, app().currentTrack!.name);
      await handler.skipToQueueItem(localIndex + 1);
      expect(app().currentIndex, 591);
      await handler.skipToQueueItem(-1);
      expect(app().currentIndex, 591);
    },
  );
}
