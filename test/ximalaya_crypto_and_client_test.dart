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

    test(
      'upgrades legacy fdfs images, parses search suggest, user anchors, track simple draft, mpay/ca fallbacks and nested replies',
      () async {
        expect(
          normalizeXimalayaImage(
            'http://fdfs.xmcdn.com/group84/M08/40/E1/wKg5JF9a59S_mobile_small.jpg',
          ),
          'https://imagev2.xmcdn.com/group84/M08/40/E1/wKg5JF9a59S.jpg',
        );
        expect(
          resizePlatformImage(
            'http://fdfs.xmcdn.com/group84/M08/40/E1/wKg5JF9a59S_mobile_small.jpg',
            512,
            platform: MusicPlatformId.ximalaya,
          ),
          'https://imagev2.xmcdn.com/group84/M08/40/E1/wKg5JF9a59S.jpg!op_type=3&columns=512&rows=512',
        );

        final ep = _rc4Base64(
          'sigMpay-buyMpay-tokMpay-1700001234',
          'xkt3a41psizxrh9l',
        );

        final mock = _MockXimalayaHttp((req) async {
          final path = req.url.path;
          if (path == '/revision/time') {
            return http.Response('1700000000000', 200);
          }
          if (path == '/suggest') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'albumResultList': [
                    {
                      'id': 40121646,
                      'keyword': '<em>三体</em>全本有声书',
                      'category': '有声图书',
                      'imgPath':
                          'http://fdfs.xmcdn.com/group84/demo_mobile_small.jpg',
                    },
                  ],
                  'queryResultList': [
                    {'keyword': '<em>三体</em>广播剧'},
                    {'keyword': '三体2黑暗森林'},
                  ],
                }),
              ),
              200,
            );
          }
          if (path == '/front/v1') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'album': {'docs': const []},
                  'track': {'docs': const []},
                  'user': {
                    'docs': [
                      {
                        'uid': 41855339,
                        'nickname': '故事FM',
                        'smallPic': '//imagev2.xmcdn.com/group54/avatar.jpg',
                        'personDescribe': '亲历者自述真实故事',
                        'followers_counts': 338837,
                        'tracks_counts': 1063,
                        'isVerified': true,
                        'anchorGrade': 12,
                      },
                    ],
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/revision/track/simple') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'trackInfo': {
                      'trackId': 2001,
                      'richIntro': '<p>01:15 嘉宾开场白</p><ul><li>核心线索回顾</li></ul>',
                      'draft': '<p>这里是本期节目的完整文字文稿。</p>',
                    },
                  },
                }),
              ),
              200,
            );
          }
          if (path.startsWith('/mobile-playpage/track/v3/baseInfo/')) {
            // Empty playUrlList to exercise Stage 2 (mpay) & Stage 3 (CA) fallbacks!
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 0,
                  'trackInfo': {
                    'trackId': int.parse(req.url.queryParameters['trackId']!),
                    'duration': 900,
                    'isPaid': false,
                    'isFree': true,
                    'playUrlList': const [],
                  },
                }),
              ),
              200,
            );
          }
          if (path.startsWith('/mobile/track/pay/2001/')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 0,
                  'domain': 'https://audiopay.cos.tx.xmcdn.com',
                  'fileId': '1*2*3',
                  'seed': 1024,
                  'ep': ep,
                  'duration': 900,
                  'totalLength': 14400000,
                  'isAuthorized': true,
                }),
              ),
              200,
            );
          }
          if (path == '/mobile/v1/track/ca/playpage/2002') {
            const rawWithEsi =
                '{"ret":0,"otherInfo":<esi:include src="/esi/test"/>,'
                '"trackInfo":{"playPathAacv164":"http://aod.cos.tx.xmcdn.com/storages/ca64.m4a","playPathAacv164Size":7200000}}';
            return http.Response.bytes(utf8.encode(rawWithEsi), 200);
          }
          if (path == '/revision/user/basic') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'uid': 41855339,
                    'nickName': '故事FM',
                    'personalSignature': '亲历者自述真实经历',
                    'fansCount': 338837,
                    'tracksCount': 1063,
                    'albumsCount': 8,
                    'anchorGrade': 12,
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/revision/user/pub') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'albumList': [
                      {
                        'id': 7878702,
                        'title': '故事FM主节目',
                        'trackCount': 997,
                        'playCount': 69361932,
                        'isFinished': 1,
                      },
                    ],
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/revision/user/track') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'trackList': [
                      {
                        'trackId': 104401,
                        'title': '最新一期故事',
                        'albumId': 7878702,
                        'albumTitle': '故事FM主节目',
                        'durationAsString': '1:05:10',
                        'playCount': 6632,
                      },
                    ],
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
                        'id': 77,
                        'content': '主评论内容',
                        'nickname': '听众甲',
                        'likes': 88,
                        'replyCount': 1,
                        'replies': [
                          {
                            'id': 7701,
                            'content': '神评二级回复',
                            'nickname': '听众乙',
                            'likes': 12,
                          },
                        ],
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
        final suggest = await client.fetchSearchSuggestions('三体');
        expect(suggest.albums.single.name, '三体全本有声书');
        expect(
          suggest.albums.single.coverUrl,
          'https://imagev2.xmcdn.com/group84/demo.jpg',
        );
        expect(suggest.keywords, ['三体广播剧', '三体2黑暗森林']);

        final searchUsers = await client.search('故事FM');
        expect(searchUsers.anchors.single.nickname, '故事FM');
        expect(searchUsers.anchors.single.followersCount, 338837);

        const t2001 = Track(
          id: 2001,
          name: '测试Mpay与文稿',
          artists: [ArtistRef(id: 41855339, name: '故事FM')],
          album: AlbumRef(
            id: 7878702,
            name: '故事FM',
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: 900000,
          platform: MusicPlatformId.ximalaya,
          albumIntro: '这是父专辑简介，不应遮蔽单集文稿',
        );
        final richLyrics = await client.fetchLyrics(t2001);
        expect(
          richLyrics.lines.map((e) => e.text),
          containsAll([
            '01:15 嘉宾开场白',
            '• 核心线索回顾',
            '── 节目文稿 ──',
            '这里是本期节目的完整文字文稿。',
          ]),
        );

        final mpayStream = await client.resolveStream(
          t2001,
          preferredQuality: AudioQualityLevel.exhigh,
        );
        expect(mpayStream?.url, contains('audiopay.cos.tx.xmcdn.com'));
        expect(mpayStream?.url, contains('sign=sigMpay'));

        const t2002 = Track(
          id: 2002,
          name: '测试CA兜底',
          artists: [ArtistRef(id: 41855339, name: '故事FM')],
          album: AlbumRef(
            id: 7878702,
            name: '故事FM',
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: 900000,
          platform: MusicPlatformId.ximalaya,
        );
        final caStream = await client.resolveStream(
          t2002,
          preferredQuality: AudioQualityLevel.higher,
        );
        expect(
          caStream?.url,
          'https://aod.cos.tx.xmcdn.com/storages/ca64.m4a',
        );

        final anchorDetail = await client.fetchAnchorDetail(41855339);
        expect(anchorDetail, isNotNull);
        expect(anchorDetail!.profile.nickname, '故事FM');
        expect(anchorDetail.albums.single.isFinished, isFalse);
        expect(anchorDetail.tracks.single.durationMs, (3600 + 300 + 10) * 1000);

        final nestedComments = await client.fetchHotComments(2001);
        expect(nestedComments.single.replies.single.content, '神评二级回复');
      },
    );

    test(
      'parses cloud play history buckets, category metadata filters, paginated book finder, curated channels, advanced search and similar albums',
      () async {
        final capturedQueries = <String, Map<String, String>>{};
        final mock = _MockXimalayaHttp((req) async {
          final path = req.url.path;
          capturedQueries[path] = req.url.queryParameters;
          if (path == '/revision/time') {
            return http.Response('1700000000000', 200);
          }
          if (path == '/revision/track/history/listen') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'today': [
                      {
                        'childId': 501,
                        'itemId': 9001,
                        'childTitle': '第12集 暗流涌动',
                        'itemTitle': '深空纪元',
                        'userName': '有声剧场',
                        'length': 1800,
                        'breakSecond': 750,
                        'endedAt': 1700005000000,
                        'itemCoverUrl': 'storages/history/cover1.jpg',
                        'orderNo': 12,
                      },
                    ],
                    'yesterday': [
                      {
                        'childId': 502,
                        'itemId': 9002,
                        'childTitle': '第1集 序章',
                        'itemTitle': '晚间历史漫谈',
                        'userName': '文史电台',
                        'length': 600,
                        'breakSecond': 598,
                        'endedAt': 1699918000000,
                      },
                    ],
                    'earlier': const [],
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/revision/category/detailCategoryPageInfo') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'category': {
                      'id': 3,
                      'displayName': '有声书',
                      'pinyin': 'youshengshu',
                    },
                    'subcategories': [
                      {'code': 'reci232', 'displayValue': '悬疑'},
                      {'code': 'wenxue', 'displayValue': '文学'},
                    ],
                    'metadata': [
                      {
                        'id': 6,
                        'name': '人群',
                        'metaValues': [
                          {'id': 1488, 'displayName': '8090'},
                        ],
                      },
                      {
                        'id': 132,
                        'name': '是否付费',
                        'metaValues': [
                          {'id': 2722, 'displayName': '免费'},
                          {'id': 2721, 'displayName': '付费'},
                        ],
                      },
                      {
                        'id': 131,
                        'name': '是否完本',
                        'metaValues': [
                          {'id': 2560, 'displayName': '已完本'},
                          {'id': 2559, 'displayName': '连载中'},
                        ],
                      },
                    ],
                    'hotWord': ['诡秘之主', '盗墓笔记'],
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/revision/category/queryCategoryPageAlbums') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'total': 2730,
                    'albums': [
                      {
                        'albumId': 8801,
                        'title': '猎罪者',
                        'coverPath': 'storages/book/liezui.jpg',
                        'anchorName': '有声的紫襟',
                        'trackCount': 320,
                        'playCount': 98000000,
                        'isPaid': false,
                        'isFinished': 2,
                      },
                    ],
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/m-revision/page/index/queryIndexTabContent') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 0,
                  'data': {
                    'moduleContent': {
                      'moduleRankDatas': [
                        {
                          'title': '音乐',
                          'rankingContentInfoList': {
                            'rankModuleInfoList': [
                              {
                                'id': 1,
                                'albumInfo': {'id': 1, 'title': '白噪音'},
                              },
                            ],
                          },
                        },
                        {
                          'title': '相声',
                          'rankingContentInfoList': {
                            'rankModuleInfoList': [
                              {
                                'id': 9101,
                                'albumInfo': {
                                  'id': 9101,
                                  'title': '郭德纲21年相声精选',
                                  'cover': 'storages/xs/gdg.jpg',
                                },
                                'statCountInfo': {
                                  'trackCount': 210,
                                  'playCount': 55000000,
                                },
                                'anchorInfo': {'id': 10, 'nickName': '德云社'},
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/revision/explore/guessYouLike') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ret': 200,
                  'data': {
                    'recommendInfoList': [
                      {
                        'albumId': 7702,
                        'albumTitle': '第二批猜你喜欢好书',
                        'albumTrackCount': 88,
                      },
                    ],
                  },
                }),
              ),
              200,
            );
          }
          if (path == '/front/v1') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'album': {
                    'docs': [
                      {
                        'id': 9001,
                        'title': '当前专辑应被排除',
                        'is_paid': false,
                        'is_finished': 2,
                      },
                      {
                        'id': 9009,
                        'title': '三体同款硬科幻',
                        'is_paid': false,
                        'is_finished': 2,
                        'tracks': 120,
                        'play': 8800000,
                        'albumRankList': {'showLabel': 'No.3 科幻畅销榜'},
                      },
                      {
                        'id': 9010,
                        'title': '付费连载应被过滤',
                        'is_paid': true,
                        'is_finished': 1,
                      },
                    ],
                  },
                  'track': {'docs': const []},
                  'user': {'docs': const []},
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final client = XimalayaClient(
          httpClient: mock,
          initialCookie: '1&_token=7788&session',
        );

        // 1. Cloud play history buckets & helpers
        final history = await client.fetchCloudPlayHistory();
        expect(history.length, 2);
        expect(history.first.periodLabel, '今天');
        expect(history.first.formattedBreakPosition, '12:30');
        expect(history.first.resumePosition, const Duration(seconds: 750));
        expect(history.first.toTrack().breakSecond, 750);
        expect(history.last.periodLabel, '昨天');
        expect(history.last.completed, isTrue);
        expect(history.last.resumePosition, Duration.zero);

        // 2. Category metadata priority & subcategories
        final meta = await client.fetchCategoryMetadata('有声书');
        expect(meta, isNotNull);
        expect(meta!.subcategories.map((s) => s.code), ['reci232', 'wenxue']);
        expect(meta.filterGroups.first.id, 131); // 是否完本 prioritized first
        expect(meta.filterGroups[1].id, 132); // 是否付费 second
        expect(meta.hotWords, ['诡秘之主', '盗墓笔记']);

        // 3. Multi-dimensional filtered book finder page
        final page = await client.fetchFilteredCategoryPage(
          category: '有声书',
          subcategoryCode: 'reci232',
          metaSelections: const {131: 2560, 132: 2722},
          sort: 3,
          page: 1,
          pageSize: 24,
        );
        expect(page.total, 2730);
        expect(page.hasMore, isTrue);
        expect(page.albums.single.name, '猎罪者');
        expect(
          capturedQueries['/revision/category/queryCategoryPageAlbums'],
          containsPair('meta', '131_2560-132_2722'),
        );
        expect(
          capturedQueries['/revision/category/queryCategoryPageAlbums'],
          containsPair('sort', '2'),
        );

        // 4. Multi-channel Home recommendations
        final channels = await client.fetchHomeCuratedChannels();
        expect(channels.length, 1);
        expect(channels.single.title, '相声评书精选');
        expect(channels.single.categoryName, '相声评书');
        expect(channels.single.albums.single.name, '郭德纲21年相声精选');

        // 5. "换一批" paged Guess You Like
        final batch2 = await client.fetchRecommendedPlaylistsPage(page: 2);
        expect(batch2.single.name, '第二批猜你喜欢好书');
        expect(
          capturedQueries['/revision/explore/guessYouLike'],
          containsPair('pageNum', '2'),
        );

        // 6. Advanced filtered search + rankLabel badge
        final filteredSearch = await client.searchAdvanced(
          '科幻',
          filter: const XimalayaSearchFilter(
            condition: 'play',
            freeOnly: true,
            finishedOnly: true,
          ),
        );
        expect(filteredSearch.playlists.length, 2);
        expect(filteredSearch.playlists.last.rankLabel, 'No.3 科幻畅销榜');
        expect(
          capturedQueries['/front/v1'],
          containsPair('is_finished', '2'),
        );
        expect(
          capturedQueries['/front/v1'],
          containsPair('paidFilter', 'true'),
        );

        // 7. Similar albums ("以书找书") excludes self
        final similar = await client.fetchSimilarAlbums(
          9001,
          title: '深空纪元',
          tags: const ['付费', '科幻', '悬疑'],
        );
        expect(similar.any((a) => a.id == 9001), isFalse);
        expect(similar.first.id, 9009);
      },
    );
  });
}
