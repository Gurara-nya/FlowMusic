import 'dart:async';

import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/player/playback_output.dart';
import 'package:flowmusic/core/player/playback_timeline.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

class _Output implements PlaybackOutput {
  final actions = <String>[];
  final states = StreamController<bool>.broadcast();
  final lengths = StreamController<Duration>.broadcast();
  final ends = StreamController<void>.broadcast();
  @override
  Stream<bool> get playing => states.stream;
  @override
  Stream<Duration> get durations => lengths.stream;
  @override
  Stream<void> get completed => ends.stream;

  Duration head = Duration.zero;
  final stale = <Duration>[];
  bool failSeek = false;
  int reads = 0;
  Completer<Duration?>? reading;
  Completer<void>? writing;
  @override
  Future<Duration?> open(String url, double volume) async {
    actions.add('open');
    return const Duration(minutes: 4);
  }

  @override
  Future<void> pause() async => actions.add('pause');
  @override
  Future<void> play() async => actions.add('play');
  @override
  Future<void> setPlaybackRate(double rate) async =>
      actions.add('rate ${rate.toStringAsFixed(2)}');
  @override
  Future<Duration?> readPosition() async {
    reads++;
    final inFlight = reading;
    if (inFlight != null) return inFlight.future;
    return stale.isEmpty ? head : stale.removeAt(0);
  }

  @override
  Future<void> seek(Duration target) async {
    actions.add('seek ${target.inSeconds}');
    if (writing != null) await writing!.future;
    if (failSeek) throw StateError('seek failed');
    head = target;
  }

  @override
  Future<void> setVolume(double volume) async {
    actions.add('volume $volume');
  }

  @override
  Future<void> dispose() async {
    actions.add('dispose');
    await Future.wait([states.close(), lengths.close(), ends.close()]);
  }
}

class _SlowClient extends FakeNeteaseClient {
  final initial = Completer<void>();
  final playlist = Completer<void>();

  @override
  Future<CollectionDetailData> fetchPlaylistDetail(int playlistId) async {
    await playlist.future;
    return super.fetchPlaylistDetail(playlistId);
  }

  @override
  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  }) async {
    if (track.id == sampleTracks.first.id) await initial.future;
    return super.resolveStream(track, preferredQuality: preferredQuality);
  }
}

void main() {
  testWidgets(
    'track races, paused quality replacement, volume and failure preserve the selected playhead',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _SlowClient();
      final devices = <_Output>[];
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          neteaseClientProvider.overrideWithValue(api),
          playbackOutputFactoryProvider.overrideWithValue(() {
            devices.add(_Output());
            return devices.last;
          }),
        ],
      );
      final controller = container.read(playerControllerProvider.notifier);
      PlaybackState read() => container.read(playerControllerProvider);
      final delayedList = controller.playPlaylist(samplePlaylists.first.id);
      final loading = controller.playQueue(sampleTracks);
      await t.pump();
      await controller.seek(const Duration(seconds: 120));
      await controller.togglePlayPause();
      expect(read().isLoading, isTrue);
      expect(read().position.inSeconds, 120);
      await controller.next();
      api.initial.complete();
      await loading;
      await t.pump();
      expect(read().currentTrack, sampleTracks[1]);
      expect(read().position, Duration.zero);
      api.playlist.complete();
      await delayedList;
      expect(read().currentTrack, sampleTracks[1]);
      expect(devices.single.actions, ['open', 'play']);
      await controller.togglePlayPause();
      await controller.seek(const Duration(seconds: 77));
      final clock = controller.timeline;
      final id = clock.epoch;
      final lyrics = read().lyrics;
      final session = devices.single;
      await controller.switchQuality(AudioQualityLevel.standard);
      await t.pump();
      expect(read().isPlaying, isFalse);
      expect(read().streamInfo!.quality, AudioQualityLevel.standard);
      expect(read().lyrics, same(lyrics));
      expect(clock.epoch, id);
      expect(clock.value, 77000);
      expect(session.actions.last, 'dispose');
      expect(devices.last.actions, ['open', 'seek 77']);
      // Selecting the current row resumes or pauses in place. The physical
      // source and playhead must not be recreated on either tap.
      await controller.selectTrack(sampleTracks, 1);
      expect(read().isPlaying, isTrue);
      await controller.selectTrack(sampleTracks, 1);
      expect(read().isPlaying, isFalse);
      expect(clock.epoch, id);
      expect(clock.value, closeTo(77000, 50));
      expect(devices.length, 2);
      final snapshot = container.read(playerPresentationProvider);
      await Future.wait([
        for (var i = 1; i <= 40; i++) controller.setVolume(i / 100),
      ]);
      expect(devices.last.actions.last, 'volume 0.4');
      expect(
        devices.last.actions.where((v) => v.startsWith('volume ')).length,
        1,
      );
      expect(prefs.getDouble('flow_player_volume_v1'), isNull);
      await t.pump(const Duration(milliseconds: 300));
      expect(prefs.getDouble('flow_player_volume_v1'), .4);
      expect(container.read(playerPresentationProvider), same(snapshot));
      await controller.seek(const Duration(seconds: 77));
      devices.last.failSeek = true;
      await controller.seek(const Duration(seconds: 133));
      expect(read().errorMessage, contains('进度'));
      expect(clock.value, 77000);
      expect(read().position.inSeconds, 77);
      container.dispose();
      await t.pump();
    },
  );

  PlaybackSession create(_Output output, List<Duration> samples) =>
      PlaybackSession(
        output: output,
        pollInterval: PlaybackTimeline.pollInterval,
        onSample: samples.add,
        onDuration: (_) {},
        onPlaying: (_) {},
        onError: (error) => fail('$error'),
        onCompleted: () => fail('late end'),
      );

  for (final playing in [false, true]) {
    testWidgets('verify stale decoder reports after seek, playing=$playing', (
      t,
    ) async {
      final device = _Output();
      final seen = <Duration>[];
      final session = create(device, seen);
      await session.open(
        'local',
        .8,
        position: Duration.zero,
        playing: playing,
      );
      await t.pump();
      seen.clear();
      device.stale.addAll([Duration.zero, const Duration(seconds: 1)]);
      const request = Duration(seconds: 126);
      await session.seek(request);
      await t.pump();
      await t.pump(PlaybackTimeline.pollInterval);
      expect(seen, isEmpty);
      await t.pump(PlaybackTimeline.pollInterval);
      expect(seen, [request]);
      if (!playing) {
        final n = device.reads;
        await t.pump(const Duration(seconds: 1));
        expect(device.reads, n);
      }
      session.dispose();
    });
  }
  testWidgets(
    'paused seek recovers an imprecise decoder and validates actual length',
    (t) async {
      final device = _Output();
      final seen = <Duration>[];
      final session = create(device, seen);
      await session.open(
        'local',
        .8,
        position: const Duration(minutes: 8),
        playing: false,
      );
      await t.pump();
      expect(device.head, const Duration(minutes: 4));
      device.lengths.add(const Duration(seconds: 30));
      await t.pump();
      seen.clear();
      device.stale.addAll(List.filled(6, const Duration(seconds: 26)));
      await session.seek(const Duration(seconds: 68));
      await t.pump();
      expect(device.head, const Duration(seconds: 30));
      for (int i = 0; i < 3; ++i) {
        expect(seen, isEmpty);
        await t.pump(PlaybackTimeline.pollInterval);
      }
      expect(seen, [const Duration(seconds: 26)]);
      final n = device.reads;
      await t.pump(const Duration(seconds: 3));
      expect(device.reads, n);
      device.stale.clear();
      device.failSeek = true;
      await expectLater(
        session.seek(const Duration(seconds: 5)),
        throwsStateError,
      );
      expect(device.reads, n);
      device.failSeek = false;
      await session.seek(const Duration(seconds: 9));
      await t.pump();
      expect(seen.last, const Duration(seconds: 9));
      session.dispose();
    },
  );
  testWidgets(
    'paused read completing after a new seek is discarded and replaced',
    (t) async {
      final out = _Output();
      final samples = <Duration>[];
      final session = create(out, samples);
      final old = out.reading = Completer<Duration?>();
      await session.open('local', .9, position: Duration.zero, playing: false);
      await t.pump();
      await session.seek(const Duration(seconds: 70));
      expect(out.reads, 1);
      out.reading = null;
      old.complete(Duration.zero);
      await t.pump();
      expect(out.reads, 2);
      expect(samples, [const Duration(seconds: 70)]);
      session.dispose();
    },
  );

  test(
    'elapsed time follows sparse jittered device reports and never recoils',
    () {
      var now = 0;
      final clock = PlaybackTimeline(nowMicros: () => now);
      clock.reset(const Duration(minutes: 4));
      clock.seek(const Duration(minutes: 2));
      expect(clock.ratio, .5);
      clock.setPlaying(true);
      var prior = clock.value;
      for (var i = 1; i < 1500; i++) {
        now += 8333;
        if (i % 22 == 0) {
          final jitter = (i % 7 - 3) * 4000;
          clock.sample(Duration(microseconds: 120000000 + now + jitter));
        }
        clock.tick();
        expect(clock.value, greaterThanOrEqualTo(prior));
        expect(clock.value - prior, lessThanOrEqualTo(11));
        expect(clock.value, closeTo(120000 + now / 1000, 16));
        prior = clock.value;
      }
      clock.setPlaying(false);
      now += 9000000;
      clock.tick();
      expect(clock.value, prior);
      expect(clock.advancing.value, isFalse);
      clock.dispose();
    },
  );
  test(
    'buffering stops prediction and a missing duration never divides by zero',
    () {
      var now = 0;
      final clock = PlaybackTimeline(nowMicros: () => now);
      clock.reset(Duration.zero);
      clock.setPlaying(true);
      expect(clock.ratio, 0);
      now = 180000;
      clock.sample(Duration.zero);
      expect(clock.advancing.value, isFalse);
      final held = clock.value;
      now += 5000000;
      clock.tick();
      expect(clock.value, held);
      clock.setDuration(const Duration(seconds: 45));
      clock.sample(const Duration(milliseconds: 340));
      now += 16667;
      clock.tick();
      expect(clock.advancing.value, isTrue);
      expect(clock.value, greaterThan(held));
      now += 3000000;
      clock.tick();
      expect(clock.advancing.value, isFalse);
      expect(clock.value, lessThan(1000));
      clock.seek(const Duration(seconds: 78));
      expect(clock.ratio, 1);
      final epoch = clock.epoch;
      clock.seek(const Duration(seconds: -5));
      expect(clock.ratio, 0);
      expect(clock.epoch, epoch);
      clock.reset(const Duration(minutes: 2));
      expect(clock.epoch, epoch + 1);
      expect(clock.value, 0);
      clock.dispose();
    },
  );

  testWidgets(
    'a slow platform cannot stack reads or undo a seek with a late response',
    (t) async {
      final output = _Output();
      final played = <Duration>[];
      final session = PlaybackSession(
        output: output,
        pollInterval: PlaybackTimeline.pollInterval,
        onDuration: (_) {},
        onPlaying: (_) {},
        onSample: played.add,
        onCompleted: () => fail('late end signal'),
        onError: (e) => fail('$e'),
      );
      final slow = output.reading = Completer<Duration?>();
      await session.open('fixture', 1, position: Duration.zero, playing: true);
      await t.pump(const Duration(milliseconds: 800));
      expect(output.reads, 1);
      final first = output.writing = Completer<void>();
      final one = session.seek(const Duration(seconds: 35));
      await t.pump();
      final two = session.seek(const Duration(seconds: 40));
      final three = session.seek(const Duration(seconds: 52));
      slow.complete(const Duration(seconds: 20));
      output.reading = null;
      await t.pump();
      expect(played, isEmpty);
      first.complete();
      output.writing = null;
      await Future.wait([one, two, three]);
      await t.pump();
      expect(output.actions, ['open', 'play', 'seek 35', 'seek 52']);
      expect(played.last, const Duration(seconds: 52));
      await session.setPlaying(false);
      await t.pump();
      final n = output.reads;
      await t.pump(const Duration(seconds: 2));
      expect(output.reads, n);
      await session.setPlaying(true);
      await t.pump();
      final old = output.reading = Completer<Duration?>();
      await t.pump(PlaybackTimeline.pollInterval);
      final before = played.length;
      session.dispose();
      old.complete(const Duration(minutes: 3));
      await t.pump();
      expect(played.length, before);
    },
  );
}
