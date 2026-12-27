import 'dart:convert';

import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/providers/netease_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'flow_test_app.dart';

class _LocalCatalog extends http.BaseClient {
  _LocalCatalog(this.body);
  final String body;
  var sent = false;
  int count = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent = true;
    count++;
    return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
  }
}

void main() {
  test(
    'large discovery data is prepared after returning control to the frame',
    () async {
      final body = jsonEncode({
        'list': [
          for (var i = 0; i < 1600; i++)
            {'id': 45 + i, 'name': '榜单 $i', 'updateFrequency': '周更'},
        ],
      });
      final catalog = _LocalCatalog(body);
      final api = NeteaseClient(httpClient: catalog);
      final result = api.fetchToplists();
      expect(
        catalog.sent,
        isFalse,
        reason: 'request preparation ran inside build',
      );
      final lists = await result;
      expect(catalog.count, 1);
      expect(lists, hasLength(1600));
      expect(lists.last.id, 1644);
      expect(lists.last.name, '榜单 1599');
      expect(lists.last.isChart, isTrue);
    },
  );

  test(
    'worker conversion keeps word timing, translation and attribution',
    () async {
      final rows = [
        for (var i = 1; i <= 650; ++i)
          '[${i * 1000},999](${i * 1000},500,0)字(${i * 1000 + 500},499,0)$i',
      ].join('\n');
      final catalog = _LocalCatalog(
        jsonEncode({
          'yrc': {'lyric': rows},
          'tlyric': {'lyric': '[00:01.00]译文'},
          'romalrc': {'lyric': '[00:01.00]zì'},
          'lyricUser': {'nickname': '本地样例'},
        }),
      );
      final api = NeteaseClient(httpClient: catalog);
      final result = await api.fetchLyrics(
        sampleTracks.first,
        preferAmllTtml: false,
      );
      expect(catalog.count, 1);
      expect(result.source, LyricsSourceKind.neteaseYrc);
      expect(result.lines, hasLength(650));
      expect(result.lines.first.translation, '译文');
      expect(result.lines.first.romanization, 'zì');
      expect(result.lines.last.words.last.startMs, 650500);
      expect(result.contributor, '本地样例');
    },
  );

  test(
    'curated word timing can still be combined with the other translation',
    () async {
      final api = NeteaseClient(httpClient: _ParallelCatalog());
      final result = await api.fetchLyrics(sampleTracks.first);
      expect(result.source, LyricsSourceKind.amllTtml);
      expect(result.lines.single.text, '字');
      expect(result.lines.single.translation, '译文');
    },
  );
}

class _ParallelCatalog extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request.url.path.endsWith('.ttml')
        ? '<tt><body><div><p begin="00:01.000" end="00:03.000"><span begin="00:01.000" end="00:03.000">字</span></p></div></body></tt>'
        : jsonEncode({
            'lrc': {'lyric': '[00:01.00]字'},
            'tlyric': {'lyric': '[00:01.00]译文'},
          });
    return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
  }
}
