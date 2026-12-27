import 'dart:convert';

import 'package:flowmusic/core/library/saved_collections.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/listening_progress.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/providers/ximalaya_client.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

class _CloudHistoryClient extends FakeXimalayaClient {
  _CloudHistoryClient() : super(initialCookie: '1&_token=7788&valid_token');

  List<XimalayaCloudHistoryEntry> cloudEntries = const [];
  final List<(int trackId, int breakSec)> reported = [];

  @override
  Future<List<XimalayaCloudHistoryEntry>> fetchCloudPlayHistory() async =>
      cloudEntries;

  @override
  Future<bool> reportCloudPlayProgress({
    required int trackId,
    required int albumId,
    required int breakSecond,
    required int durationSeconds,
    required int playedSeconds,
    required int startedAtMs,
  }) async {
    reported.add((trackId, breakSecond));
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('records local episode & album resume and resets near-complete episodes', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final xm = _CloudHistoryClient();
    final root = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        ximalayaClientProvider.overrideWithValue(xm),
      ],
    );
    addTearDown(root.dispose);

    final notifier = root.read(listeningProgressProvider.notifier);
    final ep = sampleSpokenTracks.first;

    notifier.recordProgress(
      ep,
      position: const Duration(minutes: 12, seconds: 34),
      duration: ep.duration,
      immediateSave: true,
      syncCloud: true,
      playedSeconds: 45,
    );

    expect(
      notifier.resumeOffsetFor(ep),
      const Duration(minutes: 12, seconds: 34),
    );
    final albumResume = root.read(listeningProgressProvider).albumOf(ep.album.id);
    expect(albumResume?.trackId, ep.id);
    expect(albumResume?.formattedPosition, '12:34');
    expect(xm.reported, contains((ep.id, 754)));

    // Finishing within the last 5 seconds marks episode completed and resets resume to 0:00
    notifier.recordProgress(
      ep,
      position: ep.duration - const Duration(seconds: 2),
      duration: ep.duration,
      immediateSave: true,
    );
    expect(
      root.read(listeningProgressProvider).trackOf(ep.id)?.completed,
      isTrue,
    );
    expect(notifier.resumeOffsetFor(ep), Duration.zero);
  });

  test('merges newer cloud listening history without overwriting fresher local progress', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final xm = _CloudHistoryClient();
    final root = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        ximalayaClientProvider.overrideWithValue(xm),
      ],
    );
    addTearDown(root.dispose);

    final notifier = root.read(listeningProgressProvider.notifier);
    final ep1 = sampleSpokenTracks[0];
    final ep2 = sampleSpokenTracks[1];

    notifier.recordProgress(
      ep1,
      position: const Duration(seconds: 500),
      duration: ep1.duration,
      immediateSave: true,
    );
    final localTs =
        root.read(listeningProgressProvider).trackOf(ep1.id)!.updatedAtMs;

    xm.cloudEntries = [
      // Older than local ep1 -> must NOT overwrite local 500s
      XimalayaCloudHistoryEntry(
        trackId: ep1.id,
        albumId: ep1.album.id,
        trackTitle: ep1.name,
        albumTitle: ep1.album.name,
        anchorName: '有声剧场',
        durationSec: 1860,
        breakSecond: 120,
        updatedAtMs: localTs - 60000,
      ),
      // Brand-new cloud progress on ep2 -> must merge!
      XimalayaCloudHistoryEntry(
        trackId: ep2.id,
        albumId: ep2.album.id,
        trackTitle: ep2.name,
        albumTitle: ep2.album.name,
        anchorName: '有声剧场',
        durationSec: 2140,
        breakSecond: 915,
        updatedAtMs: localTs + 60000,
      ),
    ];

    final merged = await notifier.syncFromCloud();
    expect(merged, 1);
    expect(notifier.resumeOffsetFor(ep1), const Duration(seconds: 500));
    expect(notifier.resumeOffsetFor(ep2), const Duration(seconds: 915));
    expect(
      root.read(listeningProgressProvider).albumOf(ep2.album.id)?.trackId,
      ep2.id,
    );
  });

  test('losslessly migrates 1.8 flow_spoken_shelf_v1 saved albums and episodes once', () async {
    SharedPreferences.setMockInitialValues({
      'flow_spoken_shelf_v1': [
        jsonEncode({
          'id': 9742745,
          'type': 'album',
          'title': '郭德纲单口相声精选',
          'saved': true,
        }),
        jsonEncode({
          'id': 46217135,
          'type': 'episode',
          'title': '夜雨秋灯话鬼狐（01）',
          'saved': true,
        }),
        jsonEncode({
          'id': 46217136,
          'type': 'episode',
          'title': '夜雨秋灯话鬼狐（02）',
          'saved': false,
        }),
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    final root = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        neteaseClientProvider.overrideWithValue(FakeNeteaseClient()),
        ximalayaClientProvider.overrideWithValue(FakeXimalayaClient()),
        audioEngineEnabledProvider.overrideWithValue(false),
      ],
    );
    addTearDown(root.dispose);

    final collections = root.read(savedCollectionsProvider);
    expect(
      collections.any(
        (c) =>
            c.platform == MusicPlatformId.ximalaya &&
            c.kind == CollectionKind.album &&
            c.id == 9742745 &&
            c.title == '郭德纲单口相声精选',
      ),
      isTrue,
    );

    final playback = root.read(playerControllerProvider);
    expect(
      playback
          .likedFor(MusicPlatformId.ximalaya)
          .any((t) => t.id == 46217135),
      isTrue,
    );
    expect(
      playback
          .recentFor(MusicPlatformId.ximalaya)
          .map((t) => t.id)
          .toList(),
      containsAll([46217135, 46217136]),
    );
  });
}
