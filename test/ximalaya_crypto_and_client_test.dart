import 'dart:convert';
import 'dart:typed_data';

import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/providers/ximalaya_client.dart';
import 'package:flowmusic/core/providers/ximalaya_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';

Uint8List _hex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _encryptPlayUrlForTest(String plainUrl) {
  final key = _hex('aaad3e4fd540b0f79dca95606e72bf93');
  final cipher = PaddedBlockCipherImpl(
    PKCS7Padding(),
    ECBBlockCipher(AESEngine()),
  );
  cipher.init(
    true,
    PaddedBlockCipherParameters<KeyParameter, Null>(KeyParameter(key), null),
  );
  final out = cipher.process(Uint8List.fromList(utf8.encode(plainUrl)));
  return base64Url.encode(out).replaceAll('=', '');
}

String _rc4Base64(String plain, String keyStr) {
  final key = utf8.encode(keyStr);
  final data = utf8.encode(plain);
  final s = List<int>.generate(256, (i) => i);
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 0xff;
    final tmp = s[i];
    s[i] = s[j];
    s[j] = tmp;
  }
  final out = Uint8List(data.length);
  var i = 0;
  j = 0;
  for (var k = 0; k < data.length; k++) {
    i = (i + 1) & 0xff;
    j = (j + s[i]) & 0xff;
    final tmp = s[i];
    s[i] = s[j];
    s[j] = tmp;
    out[k] = data[k] ^ s[(s[i] + s[j]) & 0xff];
  }
  return base64Encode(out);
}

class _MockXimalayaHttp extends http.BaseClient {
  _MockXimalayaHttp(this.handler);
  final Future<http.Response> Function(http.BaseRequest request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final resp = await handler(request);
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
    );
  }
}

void main() {
  group('XimalayaCrypto', () {
    test('xmSign produces valid md5 signature envelope', () {
      final sign = XimalayaCrypto.xmSign(1700000000000, clientTimeMs: 1700000000123);
      expect(
        RegExp(r'^[0-9a-f]{32}\(\d{1,2}\)1700000000000\(\d{1,2}\)1700000000123$')
            .hasMatch(sign),
        isTrue,
      );
    });

    test('decryptPlayUrl decrypts Base64url AES-128-ECB stream URLs and upgrades http', () {
      final cipherText = _encryptPlayUrlForTest(
        'http://a.xmcdn.com/storages/demo/track.m4a?sign=abc&duration=900',
      );
      final decrypted = XimalayaCrypto.decryptPlayUrl(cipherText);
      expect(
        decrypted,
        'https://a.xmcdn.com/storages/demo/track.m4a?sign=abc&duration=900',
      );
    });

    test('decryptMpayEp and buildMpayStreamUrl reconstruct signed mpay stream', () {
      final ep = _rc4Base64(
        'sig123-buy456-tok789-1700000999',
        'xkt3a41psizxrh9l',
      );
      final parts = XimalayaCrypto.decryptMpayEp(ep);
      expect(parts, ['sig123', 'buy456', 'tok789', '1700000999']);

      final url = XimalayaCrypto.buildMpayStreamUrl(
        domain: 'http://audiopay.cos.tx.xmcdn.com',
        fileId: '1*2*3',
        seed: 1024,
        ep: ep,
      );
      expect(url, isNotNull);
      final parsed = Uri.parse(url!);
      expect(parsed.scheme, 'https');
      expect(parsed.queryParameters['sign'], 'sig123');
      expect(parsed.queryParameters['buy_key'], 'buy456');
      expect(parsed.queryParameters['token'], 'tok789');
    });

    test('signTrackStatistic produces deterministic AES-128-ECB Base64url signature', () {
      final s1 = XimalayaCrypto.signTrackStatistic(
        trackId: 512308491,
        startedAtMs: 1700000000000,
        endedAtMs: 1700000025000,
        durationSec: 25,
        breakSecond: 140,
      );
      final s2 = XimalayaCrypto.signTrackStatistic(
        trackId: 512308491,
        startedAtMs: 1700000000000,
        endedAtMs: 1700000025000,
        durationSec: 25,
        breakSecond: 140,
      );
      expect(s1, isNotEmpty);
      expect(s1, equals(s2));
      expect(s1.contains('='), isFalse);
    });
  });

  group('XimalayaClient', () {
    test('parses search, paginated album, encrypted streams, locked VIP, intro and comments', () async {
      final enc128 = _encryptPlayUrlForTest(
        'https://a.xmcdn.com/storages/test/high128.mp3?duration=600',
      );
      final enc32 = _encryptPlayUrlForTest(
        'https://a.xmcdn.com/storages/test/low32.m4a?duration=600',
      );
      final encTrial = _encryptPlayUrlForTest(
        'https://a.xmcdn.com/storages/test/trial.m4a?duration=90',
      );

      final mock = _MockXimalayaHttp((req) async {
        final path = req.url.path;
        if (path == '/revision/time') {
          return http.Response('1700000000000', 200);
        }
        if (path == '/front/v1') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'album': {
                  'docs': [
                    {
                      'id': 9742745,
                      'title': '<em>三体</em>广播剧',
                      'cover_path': 'storages/demo/cover.jpg!op_type=3&columns=140',
                      'tracks': 65,
                      'nickname': '729声工场',
                    },
                  ],
                },
                'track': {
                  'docs': [
                    {
                      'id': 1001,
                      'title': '第一集 红岸基地',
                      'album_id': 9742745,
                      'album_title': '三体广播剧',
                      'nickname': '729声工场',
                      'duration': 600,
                      'is_paid': false,
                    },
                  ],
                },
              }),
            ),
            200,
          );
        }
        if (path == '/revision/album') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ret': 200,
                'data': {
                  'mainInfo': {
                    'albumTitle': '三体广播剧',
                    'cover': '//imagev2.xmcdn.com/storages/demo/cover.jpg',
                    'shortIntro': '<p>刘慈欣科幻巨著</p>',
                    'isSubscribe': true,
                    'isPaid': true,
                    'vipType': 1,
                  },
                  'anchorInfo': {'anchorId': 729, 'anchorName': '729声工场'},
                  'tracksInfo': {
                    'trackTotalCount': 65,
                    'pageNum': 1,
                    'pageSize': 30,
                    'sort': 0,
                    'lastPlayTrackId': 1002,
                    'tracks': [
                      {
                        'index': 1,
                        'trackId': 1001,
                        'title': '第一集 免费导听',
                        'duration': 600,
                        'isPaid': false,
                        'breakSecond': 125,
                      },
                    ],
                  },
                },
              }),
            ),
            200,
          );
        }
        if (path == '/revision/album/getTracksList') {
          final sort = req.url.queryParameters['sort'];
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ret': 200,
                'data': {
                  'trackTotalCount': 65,
                  'tracks': [
                    {
                      'index': sort == '1' ? 65 : 31,
                      'trackId': sort == '1' ? 1065 : 1031,
                      'title': sort == '1' ? '终章' : '第31集',
                      'duration': 720,
                      'isPaid': true,
                    },
                  ],
                },
              }),
            ),
            200,
          );
        }
        if (path.startsWith('/mobile-playpage/track/v3/baseInfo/')) {
          final tid = req.url.queryParameters['trackId'];
          if (tid == '1001') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 0,
                  'trackInfo': {
                    'trackId': 1001,
                    'intro': '<p>第一集看点</p><br/>叶文洁登上雷达峰。',
                    'duration': 600,
                    'isPaid': false,
                    'isFree': true,
                    'isAuthorized': true,
                    'playUrlList': [
                      {'type': '128KMP3', 'url': enc128, 'fileSize': 9600000},
                      {'type': 'M4A_24', 'url': enc32, 'fileSize': 2400000},
                    ],
                  },
                }),
              ),
              200,
            );
          }
          if (tid == '1002') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 0,
                  'trackInfo': {
                    'trackId': 1002,
                    'duration': 600,
                    'sampleDuration': 90,
                    'isPaid': true,
                    'isFree': false,
                    'isAuthorized': false,
                    'playUrlList': [
                      {'type': 'M4A_64', 'url': encTrial, 'fileSize': 800000},
                    ],
                  },
                }),
              ),
              200,
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ret': 0,
                'trackInfo': {
                  'trackId': 1003,
                  'duration': 600,
                  'sampleDuration': 0,
                  'isPaid': true,
                  'isFree': false,
                  'isVipFree': true,
                  'isAuthorized': false,
                  'playUrlList': const [],
                },
              }),
            ),
            200,
          );
        }
        if (path == '/revision/comment/queryComments') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ret': 200,
                'data': {
                  'comments': [
                    {
                      'id': 55,
                      'content': '不要回答！不要回答！',
                      'nickname': '红岸监听员',
                      'smallHeader': 'storages/avatar/user.jpg',
                      'likes': 1024,
                      'createAt': '2026-12',
                    },
                  ],
                },
              }),
            ),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final client = XimalayaClient(httpClient: mock);
      final searchRes = await client.search('三体');
      expect(searchRes.playlists.single.name, '三体广播剧');
      expect(
        searchRes.playlists.single.coverUrl,
        'https://imagev2.xmcdn.com/storages/demo/cover.jpg',
      );
      expect(searchRes.tracks.single.platform, MusicPlatformId.ximalaya);

      final page1 = await client.fetchAlbumPage(9742745, page: 1, ascending: true);
      expect(page1.totalTrackCount, 65);
      expect(page1.lastPlayTrackId, 1002);
      expect(page1.tracks.single.breakSecond, 125);

      final descPage = await client.fetchAlbumPage(
        9742745,
        page: 1,
        ascending: false,
      );
      expect(descPage.tracks.single.orderNo, 65);

      final hiStream = await client.resolveStream(
        page1.tracks.single,
        preferredQuality: AudioQualityLevel.exhigh,
      );
      expect(
        hiStream?.url,
        'https://a.xmcdn.com/storages/test/high128.mp3?duration=600',
      );
      expect(hiStream?.badgeText, '高清 128k');
      expect(hiStream?.isTrial, isFalse);

      final lowStream = await client.resolveStream(
        page1.tracks.single,
        preferredQuality: AudioQualityLevel.standard,
      );
      expect(
        lowStream?.url,
        'https://a.xmcdn.com/storages/test/low32.m4a?duration=600',
      );

      final intro = await client.fetchLyrics(page1.tracks.single);
      expect(intro.source, LyricsSourceKind.plainIntro);
      expect(intro.lines.map((l) => l.text).toList(), [
        '第一集看点',
        '叶文洁登上雷达峰。',
      ]);

      final trialTrack = Track(
        id: 1002,
        name: '试听分集',
        artists: const [ArtistRef(id: 1, name: '729')],
        album: const AlbumRef(
          id: 9742745,
          name: '三体广播剧',
          platform: MusicPlatformId.ximalaya,
        ),
        durationMs: 600000,
        platform: MusicPlatformId.ximalaya,
      );
      final trialStream = await client.resolveStream(
        trialTrack,
        preferredQuality: AudioQualityLevel.higher,
      );
      expect(trialStream?.isTrial, isTrue);
      expect(trialStream?.badgeText, contains('试听'));

      final lockedTrack = Track(
        id: 1003,
        name: '锁定分集',
        artists: const [ArtistRef(id: 1, name: '729')],
        album: const AlbumRef(
          id: 9742745,
          name: '三体广播剧',
          platform: MusicPlatformId.ximalaya,
        ),
        durationMs: 600000,
        platform: MusicPlatformId.ximalaya,
      );
      final lockedStream = await client.resolveStream(
        lockedTrack,
        preferredQuality: AudioQualityLevel.exhigh,
      );
      expect(lockedStream?.isLocked, isTrue);

      final comments = await client.fetchHotComments(1001);
      expect(comments.single.content, '不要回答！不要回答！');
      expect(
        comments.single.avatarUrl,
        'https://imagev2.xmcdn.com/storages/avatar/user.jpg',
      );
    });
  });
}
