import 'dart:async';
import 'dart:ui' show Size;

import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/features/home/home_page.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flowmusic/widgets/playlist_zoom_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

class _Independent extends FakeNeteaseClient {
  final songs = Completer<List<Track>>();
  final lists = Completer<List<PlaylistSummary>>();
  final charts = Completer<List<PlaylistSummary>>();
  @override
  Future<List<Track>> fetchDailyRecommendedSongs() => songs.future;
  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylists({int limit = 16}) =>
      lists.future;
  @override
  Future<List<PlaylistSummary>> fetchToplists() => charts.future;
}

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'on a tablet, a short playlist response cannot displace the songs below it',
    (t) async {
      final client = _Independent();
      final app = await FlowTestApp.open(
        t,
        platform: TargetPlatform.android,
        size: const Size(1300, 1040),
        client: client,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final heading = find.text('热门新歌');
      client.songs.complete(sampleTracks);
      await app.run(550);
      final start = t.getTopLeft(heading);
      client.lists.complete(samplePlaylists.take(2).toList());
      client.charts.complete(sampleToplists);
      for (var i = 0; i < 55; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getTopLeft(heading), start, reason: 'frame $i');
      }
      expect(find.byType(PlaylistZoomCard), findsWidgets);
      await app.close();
    },
  );

  testWidgets(
    'a slow chart request cannot block the first song or shift the headline',
    (t) async {
      final client = _Independent();
      final app = await FlowTestApp.open(
        t,
        platform: TargetPlatform.android,
        size: FlowTestApp.phone,
        client: client,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final heading = find.text('甄选歌单');
      expect(heading, findsOneWidget);
      final y = t.getTopLeft(heading);
      expect(find.text('今日热歌'), findsOneWidget);
      client.songs.complete(sampleTracks);
      await app.run(750);
      expect(t.getTopLeft(heading), y);
      expect(find.text('热门新歌'), findsOneWidget);
      expect(find.byType(TrackArtwork), findsWidgets);
      client.lists.complete(samplePlaylists);
      await app.run(810);
      expect(t.getTopLeft(heading), y);
      expect(find.byType(PlaylistZoomCard), findsWidgets);
      final first = t.getRect(find.byType(PlaylistZoomCard).first);
      client.charts.completeError(StateError('offline'));
      await app.run(720);
      expect(find.textContaining('加载推荐内容失败'), findsNothing);
      expect(t.getRect(find.byType(PlaylistZoomCard).first), first);
      expect(find.text('热门新歌'), findsOneWidget);
      await app.close();
    },
  );

  testWidgets(
    'a ready playlist is usable before songs and charts and survives late data',
    (t) async {
      final client = _Independent();
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
        client: client,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      client.lists.complete(samplePlaylists);
      await app.run(670);
      final cover = find.byType(PlaylistZoomCard).first;
      expect(cover, findsOneWidget);
      final original = t.element(cover);
      await t.tap(find.text('深夜光学氛围精选').first);
      await app.run(860);
      expect(find.byKey(const ValueKey('detail_track_list')), findsOneWidget);
      client.charts.complete(sampleToplists);
      client.songs.complete(sampleTracks);
      await app.run(430);
      await t.binding.handlePopRoute();
      await app.run(1040);
      expect(t.element(cover), same(original));
      expect(find.byType(HomePage), findsOneWidget);
      await app.close();
    },
  );
}
