import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart' as system;
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/playback_output.dart';
import 'package:flowmusic/core/player/player_controller.dart';
import 'package:flowmusic/core/player/recent_history_sync.dart';
import 'package:flowmusic/core/player/system_playback.dart';
import 'package:flowmusic/core/providers/ximalaya_client.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/player/karaoke_lyrics_view.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flowmusic/widgets/mini_player_dock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

class _CloudNeteaseClient extends FakeNeteaseClient {
  _CloudNeteaseClient({super.initialCookie});

  final List<(int, bool)> syncedLikes = [];

  @override
  Future<List<NeteaseCloudHistoryEntry>> fetchCloudRecentSongs({
    int limit = 100,
    int? uid,
  }) async => const [
    NeteaseCloudHistoryEntry(
      track: Track(
        id: 77701,
        name: '云端刚听的歌',
        artists: [ArtistRef(id: 9, name: '云端乐队')],
        album: AlbumRef(id: 90, name: '跨端同步集'),
        durationMs: 210000,
      ),
      playedAtMs: 1700009000000,
    ),
  ];

  @override
  Future<List<PlaylistSummary>> fetchCloudRecentCollections({
    int limit = 18,
  }) async => const [
    PlaylistSummary(
      id: 5501,
      name: '云端常听通勤歌单',
      trackCount: 45,
      creatorName: '我的云音乐',
    ),
  ];

  @override
  Future<List<Track>> fetchLikedTracks(int uid, {int limit = 120}) async => [
    sampleTracks.last,
  ];

  @override
  Future<bool> setTrackLike(int trackId, {required bool like}) async {
    syncedLikes.add((trackId, like));
    return true;
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'startup syncs NetEase + Ximalaya cloud recent history onto Home, restores exact breakpoint silently, and supports dual search',
    (t) async {
      final neClient = _CloudNeteaseClient(initialCookie: 'MUSIC_U=valid_token');
      final xmClient = FakeXimalayaClient(
        initialCookie: '1&_token=7788&valid_session',
        cloudHistory: const [
          XimalayaCloudHistoryEntry(
            trackId: 88009,
            albumId: 9001,
            trackTitle: '第 9 集 · 面壁计划',
            albumTitle: '深空纪元有声剧',
            anchorName: '有声剧场',
            durationSec: 1800,
            breakSecond: 615,
            updatedAtMs: 1700008000000,
            periodGroup: 'today',
            orderNo: 9,
          ),
        ],
      );

      final savedSession = jsonEncode({
        'track': sampleSpokenTracks.first.toJson(),
        'positionMs': 435000,
        'durationMs': 1860000,
        'updatedAtMs': 1700009500000,
      });

      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
        withInitialTrack: false,
        client: neClient,
        ximalayaClient: xmClient,
        extraPrefs: {
          'flow_netease_cookie': 'MUSIC_U=valid_token',
          'flow_netease_profile':
              '{"userId":12345,"nickname":"云村常客","vipType":11}',
          'flow_ximalaya_cookie': '1&_token=7788&valid_session',
          'flow_ximalaya_profile':
              '{"uid":7788,"nickname":"流光听书人","isVip":true}',
          'flow_last_playback_session_v1': savedSession,
        },
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      // 1. Exact saved breakpoint restored silently on startup (not auto-playing)
      final initialPlayback = app.state.read(playerControllerProvider);
      expect(initialPlayback.isPlaying, isFalse);
      expect(initialPlayback.currentTrack?.id, sampleSpokenTracks.first.id);
      expect(initialPlayback.position, const Duration(seconds: 435));

      // 2. Both Ximalaya Continue Listening and NetEase Cloud Recent Plays render on Home!
      expect(find.text('喜马拉雅 · 继续收听'), findsOneWidget);
      expect(find.text('第 9 集 · 面壁计划'), findsOneWidget);
      expect(find.text('网易云 · 最近播放'), findsOneWidget);
      expect(find.text('云端刚听的歌'), findsOneWidget);
      expect(
        app.state.read(recentHistorySyncProvider).neteaseRecentCollections.first.name,
        '云端常听通勤歌单',
      );

      // 3. Cloud red-heart song merged & toggling like syncs back to NetEase Cloud
      expect(
        app.state.read(playerControllerProvider).isLiked(sampleTracks.last),
        isTrue,
      );
      await app.state
          .read(playerControllerProvider.notifier)
          .toggleLike(sampleTracks.first);
      expect(neClient.syncedLikes.last, (sampleTracks.first.id, true));

      // 4. Unified dual-platform search on Home finds both NetEase & Ximalaya items
      await t.tap(
        find
            .byWidgetPredicate(
              (w) => w is GlyphIcon && w.glyph == Glyphs.search,
            )
            .hitTestable()
            .first,
      );
      await app.run(650);
      await t.enterText(find.byType(EditableText).first, '深空');
      await app.run(750);
      expect(find.text('综合'), findsOneWidget);
      expect(find.text('网易云单曲'), findsOneWidget);
      expect(find.text('喜马拉雅有声专辑'), findsOneWidget);

      await app.close();
    },
  );

  testWidgets(
    'mini-player rolls live synced lyrics, portrait cover embeds 2-line lyric preview, and remembers panel preference',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final ctrl = app.state.read(playerControllerProvider.notifier);
      await ctrl.playQueue(sampleTracks);
      await ctrl.seek(const Duration(milliseconds: 4500));
      await app.run(600);

      // 1. Minimized bottom dock shows active lyric line ('穿越棱镜之夜')
      expect(
        find.descendant(
          of: find.byType(PersistentMiniPlayerHost),
          matching: find.text('穿越棱镜之夜'),
        ),
        findsOneWidget,
      );

      // 2. Open phone portrait player -> Cover mode shows 2-line inline lyric preview
      await t.tap(find.byKey(const ValueKey('player-sleeve')));
      await app.run(820);
      final inlinePreview = find.byKey(const ValueKey('player-inline-lyrics'));
      expect(inlinePreview, findsOneWidget);
      expect(
        find.descendant(of: inlinePreview, matching: find.text('穿越棱镜之夜')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inlinePreview,
          matching: find.text('Across the prism night'),
        ),
        findsOneWidget,
      );

      // 3. Tapping inline lyric preview morphs smoothly to full-screen KaraokeLyricsView & saves mode
      app.forget();
      await t.tap(inlinePreview);
      await app.run(800);
      app.expectSmooth('tap inline cover lyric preview into KaraokeLyricsView');
      expect(find.byType(KaraokeLyricsView), findsOneWidget);
      expect(
        app.state
            .read(sharedPreferencesProvider)
            .getInt('flow_preferred_player_mode'),
        1,
      );

      await app.close();
    },
  );

  testWidgets(
    'Android SystemPlayback switches custom notification controls between music heart-like and spoken ±15s',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final root = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          neteaseClientProvider.overrideWithValue(FakeNeteaseClient()),
          ximalayaClientProvider.overrideWithValue(FakeXimalayaClient()),
          audioEngineEnabledProvider.overrideWithValue(false),
        ],
      );
      final player = root.read(playerControllerProvider.notifier);
      final handler = SystemPlayback(
        root,
        artwork: (_) => Future.value(null),
      );
      addTearDown(() {
        handler.dispose();
        root.dispose();
      });

      // 1. NetEase music notification has skipPrev, pause, skipNext + heart outline custom action
      await player.playQueue(sampleTracks);
      var controls = handler.playbackState.value.controls;
      expect(controls.length, 4);
      expect(controls[3].customAction?.name, SystemPlayback.customActionToggleLike);
      expect(controls[3].androidIcon, 'drawable/ic_notif_heart_outline');

      // Trigger notification heart custom action -> likes track & swaps icon to filled heart!
      await handler.customAction(SystemPlayback.customActionToggleLike);
      expect(
        root.read(playerControllerProvider).isLiked(sampleTracks.first),
        isTrue,
      );
      controls = handler.playbackState.value.controls;
      expect(controls[3].androidIcon, 'drawable/ic_notif_heart_filled');

      // 2. Ximalaya spoken notification switches to [-15s, pause, +15s, next episode]
      await player.playQueue(sampleSpokenTracks.take(2).toList());
      await player.seek(const Duration(seconds: 40));
      controls = handler.playbackState.value.controls;
      expect(controls[0].customAction?.name, SystemPlayback.customActionRewind15);
      expect(controls[1].action, system.MediaAction.pause);
      expect(controls[2].customAction?.name, SystemPlayback.customActionForward15);
      expect(controls[3].action, system.MediaAction.skipToNext);

      await handler.customAction(SystemPlayback.customActionRewind15);
      expect(
        root.read(playerControllerProvider).position.inSeconds,
        25,
      );
      await handler.customAction(SystemPlayback.customActionForward15);
      expect(
        root.read(playerControllerProvider).position.inSeconds,
        40,
      );

      // 3. Android 11+ Media Resumption ('recent') & Car Bluetooth / Android Auto Browse Tree
      final recentItems = await handler.getChildren(
        system.AudioService.recentRootId,
      );
      expect(recentItems.single.id, 'ximalaya:${sampleSpokenTracks.first.id}');
      expect(recentItems.single.playable, isTrue);

      final rootFolders = await handler.getChildren(
        system.AudioService.browsableRootId,
      );
      final folderIds = rootFolders.map((m) => m.id).toSet();
      expect(folderIds, contains(SystemPlayback.folderQueue));
      expect(folderIds, contains(SystemPlayback.folderNeteaseRecent));
      expect(folderIds, contains(SystemPlayback.folderXimalayaRecent));
      expect(folderIds, contains(SystemPlayback.folderLiked));

      final neteaseRecentItems = await handler.getChildren(
        SystemPlayback.folderNeteaseRecent,
      );
      expect(neteaseRecentItems, isNotEmpty);

      // 1-tap search + playFromMediaId from Bluetooth car head-unit & voice search
      final searched = await handler.search('棱镜');
      expect(searched, isNotEmpty);
      await handler.playFromMediaId('netease:${sampleTracks[1].id}');
      expect(
        root.read(playerControllerProvider).currentTrack?.id,
        sampleTracks[1].id,
      );
      await handler.playFromSearch('棱镜');
      expect(root.read(playerControllerProvider).isPlaying, isTrue);
    },
  );

  testWidgets(
    'notification/widget tap expands NowPlayingPage smoothly and mid-stream drop auto-recovers once at exact playhead',
    (t) async {
      final outputs = <_FlakyTestOutput>[];
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
        outputFactory: () {
          final out = _FlakyTestOutput();
          outputs.add(out);
          return out;
        },
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final ctrl = app.state.read(playerControllerProvider.notifier);
      await ctrl.playQueue(sampleTracks);
      await app.run(220);
      expect(outputs.length, 1);
      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);

      // Advance playhead to 68s, then simulate mobile network switch / expired CDN drop
      outputs.first.currentPos = const Duration(seconds: 68);
      await app.run(250);
      expect(
        app.state.read(playerControllerProvider).position.inSeconds,
        68,
      );
      outputs.first.failStream('HTTP 403 expired CDN URL');
      await app.run(250);

      // Automatically re-resolved fresh URL once and reopened at 68s!
      expect(outputs.length, 2);
      expect(app.state.read(playerControllerProvider).isPlaying, isTrue);
      expect(app.state.read(playerControllerProvider).errorMessage, isNull);
      expect(
        outputs.last.lastSeek?.inSeconds,
        68,
      );

      // Simulate tapping Android media notification -> expands NowPlayingPage smoothly!
      app.forget();
      requestExpandPlayerSurface();
      await app.run(820);
      app.expectSmooth('notification tap springs open NowPlayingPage');
      expect(find.byKey(const ValueKey('player-inline-lyrics')), findsOneWidget);

      await app.close();
    },
  );
}

class _FlakyTestOutput implements PlaybackOutput {
  final _playing = StreamController<bool>.broadcast();
  final _durations = StreamController<Duration>.broadcast();
  final _completed = StreamController<void>.broadcast();
  Duration currentPos = Duration.zero;
  Duration? lastSeek;

  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Stream<Duration> get durations => _durations.stream;
  @override
  Stream<void> get completed => _completed.stream;

  @override
  Future<Duration?> open(String url, double volume) async {
    return const Duration(seconds: 210);
  }

  @override
  Future<Duration?> readPosition() async => currentPos;

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
    currentPos = position;
  }

  @override
  Future<void> play() async {
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    _playing.add(false);
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setPlaybackRate(double rate) async {}

  void failStream(Object err) {
    if (!_playing.isClosed) _playing.addError(err);
  }

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _durations.close();
    await _completed.close();
  }
}
