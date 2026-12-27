import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;

import '../models/lyric_models.dart';
import '../models/music_models.dart';
import 'music_provider.dart';
import 'ximalaya_crypto.dart';

class XimalayaQrTicket {
  const XimalayaQrTicket({required this.qrId, required this.pngBytes});

  final String qrId;
  final Uint8List pngBytes;
}

class XimalayaQrPollResult {
  const XimalayaQrPollResult({
    required this.code,
    required this.message,
    this.cookieString,
  });

  /// 32000 = waiting scan, 32001 = scanned waiting confirm, 0 = authorized
  final int code;
  final String message;
  final String? cookieString;

  bool get isSuccess => code == 0;
  bool get isWaiting => code == 32000;
  bool get isScanned => code == 32001;
  bool get isExpired => !isSuccess && !isWaiting && !isScanned;
}

class XimalayaCloudHistoryEntry {
  const XimalayaCloudHistoryEntry({
    required this.trackId,
    required this.albumId,
    required this.trackTitle,
    required this.albumTitle,
    required this.anchorName,
    required this.durationSec,
    required this.breakSecond,
    required this.updatedAtMs,
    this.coverUrl,
  });

  final int trackId;
  final int albumId;
  final String trackTitle;
  final String albumTitle;
  final String anchorName;
  final int durationSec;
  final int breakSecond;
  final int updatedAtMs;
  final String? coverUrl;
}

/// Pure-Dart Ximalaya client implementing [MusicProvider].
/// Connects directly to Ximalaya Web/Mobile endpoints with `xm-sign` and
/// AES-128-ECB / RC4 stream decryption, plus optional custom fallback API.
class XimalayaClient implements MusicProvider {
  XimalayaClient({
    http.Client? httpClient,
    String initialCookie = '',
    String customApiBaseUrl = '',
  }) : _http = httpClient ?? http.Client(),
       _cookieString = initialCookie,
       _customApiBaseUrl = _normalizeBaseUrl(customApiBaseUrl) {
    _rebuildCookieMap(_cookieString);
  }

  static const List<String> exploreCategories = [
    '全部',
    '有声书',
    '播客',
    '相声评书',
    '历史',
    '人文',
    '悬疑',
    '儿童',
    '商业财经',
    '科技',
  ];

  static const Map<String, int> _categoryIds = {
    '有声书': 3,
    '相声评书': 12,
    '历史': 9,
    '人文': 39,
    '儿童': 6,
    '商业财经': 8,
    '情感': 10,
    '科技': 18,
  };

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const String _mobileAppUserAgent =
      'ting_9.1.72(iPhone,iOS 17.4,iPhone15,2)';

  static final String _anonymousLogId = () {
    final rng = Random(2026);
    String hex(int n) => List.generate(
      n,
      (_) => rng.nextInt(16).toRadixString(16),
    ).join();
    return 'h5&${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}&2.4.18';
  }();

  final http.Client _http;
  String _cookieString;
  String _customApiBaseUrl;
  final Map<String, String> _cookies = {};
  final Map<int, String> _introCache = {};

  int? _serverOffsetMs;
  int _lastTimeSyncLocalMs = 0;

  @override
  MusicPlatformId get platformId => MusicPlatformId.ximalaya;

  String get cookieString => _cookieString;
  String get customApiBaseUrl => _customApiBaseUrl;
  bool get hasCustomApi => _customApiBaseUrl.isNotEmpty;

  bool get hasLoginCookie =>
      (_cookies['1&_token'] ?? '').isNotEmpty ||
      (_cookies['_token'] ?? '').isNotEmpty ||
      (_cookies['xm_login_token'] ?? '').isNotEmpty;

  void updateCookie(String rawCookie) {
    _cookieString = rawCookie.trim();
    _rebuildCookieMap(_cookieString);
  }

  void updateCustomApiBaseUrl(String url) {
    _customApiBaseUrl = _normalizeBaseUrl(url);
  }

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  void _rebuildCookieMap(String raw) {
    _cookies.clear();
    if (raw.trim().isEmpty) return;

    if (!raw.contains('=')) {
      _cookies['1&_token'] = raw.trim();
      _cookieString = '1&_token=${raw.trim()}';
      return;
    }

    for (final part in raw.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final k = part.substring(0, idx).trim();
      final v = part.substring(idx + 1).trim();
      if (k.isEmpty || v.isEmpty) continue;
      final lower = k.toLowerCase();
      if (lower == 'path' ||
          lower == 'expires' ||
          lower == 'max-age' ||
          lower == 'domain' ||
          lower == 'samesite' ||
          lower == 'httponly' ||
          lower == 'secure') {
        continue;
      }
      _cookies[k] = v;
    }
  }

  String _buildCookieHeader() {
    final merged = <String, String>{
      '_xmLog': _anonymousLogId,
      ..._cookies,
    };
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  void _absorbSetCookie(String? setCookieHeader) {
    if (setCookieHeader == null || setCookieHeader.isEmpty) return;
    final matches = RegExp(
      r'(1&_token|_token|xm_login_token|1&remember_me|HWWAFSESID|HWWAFSESTIME)=([^;,\s]+)',
    ).allMatches(setCookieHeader);
    var changedAuth = false;
    for (final m in matches) {
      final key = m.group(1)!;
      final val = m.group(2)!;
      if (val.isEmpty || val == '""' || val == 'deleted') continue;
      if (_cookies[key] != val) {
        _cookies[key] = val;
        if (!key.startsWith('HWWAF')) changedAuth = true;
      }
    }
    if (changedAuth) {
      _cookieString = _cookies.entries
          .where((e) => !e.key.startsWith('HWWAF'))
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
    }
  }

  Future<int> _serverTimeMs() async {
    final localNow = DateTime.now().millisecondsSinceEpoch;
    if (_serverOffsetMs != null &&
        localNow - _lastTimeSyncLocalMs < 10 * 60 * 1000) {
      return localNow + _serverOffsetMs!;
    }
    try {
      final resp = await _http
          .get(
            Uri.parse('https://www.ximalaya.com/revision/time'),
            headers: {
              'User-Agent': _desktopUserAgent,
              'Referer': 'https://www.ximalaya.com/',
            },
          )
          .timeout(const Duration(seconds: 6));
      _absorbSetCookie(resp.headers['set-cookie']);
      final parsed = int.tryParse(resp.body.trim());
      if (parsed != null && parsed > 0) {
        final afterNow = DateTime.now().millisecondsSinceEpoch;
        _serverOffsetMs = parsed - afterNow;
        _lastTimeSyncLocalMs = afterNow;
        return parsed;
      }
    } catch (_) {}
    return localNow + (_serverOffsetMs ?? 0);
  }

  Future<Map<String, String>> _webHeaders({
    String referer = 'https://www.ximalaya.com/',
    bool signed = true,
  }) async {
    final serverMs = signed ? await _serverTimeMs() : 0;
    return {
      'User-Agent': _desktopUserAgent,
      'Referer': referer,
      'Accept': 'application/json, text/plain, */*',
      'Cookie': _buildCookieHeader(),
      if (signed) 'xm-sign': XimalayaCrypto.xmSign(serverMs),
    };
  }

  Future<Map<String, dynamic>> _getWebJson(
    String url, {
    String referer = 'https://www.ximalaya.com/',
    bool signed = true,
  }) async {
    final headers = await _webHeaders(referer: referer, signed: signed);
    final resp = await _http
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 12));
    _absorbSetCookie(resp.headers['set-cookie']);
    if (resp.statusCode >= 400) {
      throw Exception('喜马拉雅请求失败 (HTTP ${resp.statusCode})');
    }
    return _decodeJson(resp.bodyBytes);
  }

  Future<Map<String, dynamic>> _postWebJson(
    String url,
    Map<String, dynamic> payload, {
    String referer = 'https://www.ximalaya.com/',
    bool formEncoded = false,
  }) async {
    final headers = await _webHeaders(referer: referer);
    final resp = await _http
        .post(
          Uri.parse(url),
          headers: {
            ...headers,
            'Origin': 'https://www.ximalaya.com',
            'Content-Type': formEncoded
                ? 'application/x-www-form-urlencoded;charset=UTF-8'
                : 'application/json;charset=UTF-8',
          },
          body: formEncoded
              ? payload.map((k, v) => MapEntry(k, '$v'))
              : jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    _absorbSetCookie(resp.headers['set-cookie']);
    return _decodeJson(resp.bodyBytes);
  }

  Future<Map<String, dynamic>> _getCustomApi(
    String path, [
    Map<String, String>? query,
  ]) async {
    if (!hasCustomApi) {
      throw StateError('No custom Ximalaya API configured');
    }
    final baseUri = Uri.parse('$_customApiBaseUrl$path');
    final mergedQuery = <String, String>{
      ...?query,
      if (_cookieString.isNotEmpty) 'cookie': _cookieString,
    };
    final resp = await _http
        .get(
          baseUri.replace(queryParameters: mergedQuery),
          headers: {'User-Agent': 'FlowMusic/1.9'},
        )
        .timeout(const Duration(seconds: 10));
    return _decodeJson(resp.bodyBytes);
  }

  static Future<Map<String, dynamic>> _decodeJson(List<int> bytes) async {
    if (bytes.length < 32 * 1024) return _parseJson(bytes);
    return compute(_parseJson, bytes, debugLabel: 'ximalaya.catalog');
  }

  static Map<String, dynamic> _parseJson(List<int> bytes) {
    final text = utf8.decode(bytes, allowMalformed: true).trim();
    if (text.isEmpty || text.startsWith('<')) return const {};
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{'data': decoded};
  }

  void _rememberIntro(int trackId, Object? rawIntro) {
    if (trackId <= 0 || rawIntro == null) return;
    final s = rawIntro.toString().trim();
    if (s.isEmpty) return;
    if (_introCache.length > 256) {
      _introCache.remove(_introCache.keys.first);
    }
    _introCache[trackId] = s;
  }

  // ---------------------------------------------------------------------------
  // Authentication, Subscriptions & Cloud Listening History
  // ---------------------------------------------------------------------------

  Future<XimalayaQrTicket> createQrLoginTicket() async {
    final resp = await _http
        .get(
          Uri.parse('https://passport.ximalaya.com/web/qrCode/gen?level=L'),
          headers: {
            'User-Agent': _desktopUserAgent,
            'Referer': 'https://passport.ximalaya.com/',
            'Cookie': _buildCookieHeader(),
          },
        )
        .timeout(const Duration(seconds: 10));
    _absorbSetCookie(resp.headers['set-cookie']);
    final json = await _decodeJson(resp.bodyBytes);
    final qrId = (json['qrId'] ?? '').toString().trim();
    var img = (json['img'] ?? '').toString().trim();
    if (qrId.isEmpty || img.isEmpty) {
      throw Exception('获取喜马拉雅二维码失败 (${json['msg'] ?? json['ret']})');
    }
    final comma = img.indexOf(',');
    if (img.startsWith('data:') && comma >= 0) {
      img = img.substring(comma + 1);
    }
    return XimalayaQrTicket(
      qrId: qrId,
      pngBytes: Uint8List.fromList(base64Decode(img)),
    );
  }

  Future<XimalayaQrPollResult> pollQrLoginStatus(String qrId) async {
    final ts = await _serverTimeMs();
    final resp = await _http
        .get(
          Uri.parse('https://passport.ximalaya.com/web/qrCode/check/$qrId/$ts'),
          headers: {
            'User-Agent': _desktopUserAgent,
            'Referer': 'https://passport.ximalaya.com/',
            'Cookie': _buildCookieHeader(),
          },
        )
        .timeout(const Duration(seconds: 10));
    _absorbSetCookie(resp.headers['set-cookie']);
    final json = await _decodeJson(resp.bodyBytes);
    final ret = _asInt(json['ret'], fallback: -1);
    final msg = (json['msg'] ?? '').toString();

    if (ret == 0) {
      final token = json['token']?.toString();
      final uid = json['uid']?.toString();
      if (!hasLoginCookie && token != null && token.isNotEmpty) {
        final combined = (uid != null && uid.isNotEmpty && !token.contains('&'))
            ? '$uid&$token'
            : token;
        _cookies['1&_token'] = combined;
        _cookieString = _cookies.entries
            .where((e) => !e.key.startsWith('HWWAF'))
            .map((e) => '${e.key}=${e.value}')
            .join('; ');
      }
      return XimalayaQrPollResult(
        code: 0,
        message: msg.isEmpty ? '登录成功' : msg,
        cookieString: _cookieString,
      );
    }

    return XimalayaQrPollResult(code: ret, message: msg);
  }

  Future<XimalayaAccountProfile?> fetchCurrentAccount() async {
    if (!hasLoginCookie) return null;
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/main/getCurrentUser',
      );
      if (_asInt(json['ret']) == 200 && json['data'] is Map<String, dynamic>) {
        final data = json['data'] as Map<String, dynamic>;
        if (_asInt(data['uid']) > 0) {
          return XimalayaAccountProfile.fromJson(data);
        }
      }
    } catch (_) {}

    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/my/getCurrentUserInfo',
      );
      if (_asInt(json['ret']) == 200 && json['data'] is Map<String, dynamic>) {
        final data = json['data'] as Map<String, dynamic>;
        if (_asInt(data['uid'] ?? data['userId']) > 0) {
          return XimalayaAccountProfile.fromJson({
            ...data,
            'nickname': data['userTitle'] ?? data['nickname'],
            'avatarUrl': data['cover'] ?? data['mobileSmallPic'],
          });
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<PlaylistSummary>> fetchSubscribedAlbums({
    int page = 1,
    int pageSize = 48,
  }) async {
    if (!hasLoginCookie) return const [];
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/my/getSubscriptionSynthesize?pageNum=$page&pageSize=$pageSize',
        referer: 'https://www.ximalaya.com/my/subscribed',
      );
      final list =
          (json['data'] as Map<String, dynamic>?)?['albumsInfo'] as List?;
      if (list != null && list.isNotEmpty) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(_summaryFromSubscribedRow)
            .where((a) => a.id > 0)
            .toList();
      }
    } catch (_) {}

    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/album/v1/sub/comprehensive?num=$page&size=$pageSize&subValue=2&category=all',
        referer: 'https://www.ximalaya.com/my/subscribed',
      );
      final list =
          (json['data'] as Map<String, dynamic>?)?['albumsInfo'] as List?;
      if (list != null) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(_summaryFromSubscribedRow)
            .where((a) => a.id > 0)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<bool> setAlbumSubscription(
    int albumId, {
    required bool subscribe,
  }) async {
    if (!hasLoginCookie || albumId <= 0) return false;
    final endpoint = subscribe
        ? 'https://www.ximalaya.com/revision/subscription/setSubscriptionAlbum'
        : 'https://www.ximalaya.com/revision/subscription/cancelSubscriptionAlbum';
    try {
      final res = await _postWebJson(
        endpoint,
        {'albumId': albumId},
        referer: 'https://www.ximalaya.com/album/$albumId',
      );
      if (_asInt(res['ret']) == 200) return true;
      final formRes = await _postWebJson(
        endpoint,
        {'albumId': albumId},
        referer: 'https://www.ximalaya.com/album/$albumId',
        formEncoded: true,
      );
      return _asInt(formRes['ret']) == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<XimalayaCloudHistoryEntry>> fetchCloudPlayHistory() async {
    if (!hasLoginCookie) return const [];
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/track/history/listen',
        referer: 'https://www.ximalaya.com/my/listened',
      );
      if (_asInt(json['ret']) != 200 || json['data'] is! Map<String, dynamic>) {
        return const [];
      }
      final data = json['data'] as Map<String, dynamic>;
      final combined = <Map<String, dynamic>>[
        ...?((data['today'] as List?)?.whereType<Map<String, dynamic>>()),
        ...?((data['yesterday'] as List?)?.whereType<Map<String, dynamic>>()),
        ...?((data['earlier'] as List?)?.whereType<Map<String, dynamic>>()),
      ];
      final out = <XimalayaCloudHistoryEntry>[];
      for (final row in combined) {
        final trackId = _asInt(row['childId'] ?? row['trackId']);
        final albumId = _asInt(row['itemId'] ?? row['albumId']);
        if (trackId <= 0) continue;
        out.add(
          XimalayaCloudHistoryEntry(
            trackId: trackId,
            albumId: albumId,
            trackTitle: (row['childTitle'] ?? row['trackTitle'] ?? '有声单集')
                .toString(),
            albumTitle: (row['itemTitle'] ?? row['albumName'] ?? '喜马拉雅')
                .toString(),
            anchorName: (row['userName'] ?? row['anchorName'] ?? '喜马拉雅主播')
                .toString(),
            durationSec: _asInt(row['length'] ?? row['duration']),
            breakSecond: _asInt(row['breakSecond']),
            updatedAtMs: _asInt(row['startedAt'] ?? row['endedAt']),
            coverUrl: normalizeXimalayaImage(
              row['itemCoverUrl'] ?? row['trackCover'],
            ),
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<bool> reportCloudPlayProgress({
    required int trackId,
    required int albumId,
    required int breakSecond,
    required int durationSeconds,
    required int playedSeconds,
    required int startedAtMs,
  }) async {
    if (!hasLoginCookie || trackId <= 0) return false;
    try {
      final countRes = await _postWebJson(
        'https://www.ximalaya.com/nyx/v2/track/count/web',
        {'trackId': trackId, 'device': 'web'},
        formEncoded: true,
      );
      final token = (countRes['data'] is Map)
          ? (countRes['data'] as Map)['token']?.toString()
          : null;
      final endedAtMs = await _serverTimeMs();
      final effectiveStart = startedAtMs > 0
          ? startedAtMs
          : (endedAtMs - max(1, playedSeconds) * 1000);
      final sign = XimalayaCrypto.signTrackStatistic(
        trackId: trackId,
        startedAtMs: effectiveStart,
        endedAtMs: endedAtMs,
        durationSec: max(1, playedSeconds),
        breakSecond: max(0, breakSecond),
      );
      final statRes = await _postWebJson(
        'https://www.ximalaya.com/nyx/v2/track/statistic/web',
        {
          'trackId': trackId,
          if (albumId > 0) 'albumId': albumId,
          'startedAt': effectiveStart,
          'endedAt': endedAtMs,
          'duration': max(1, playedSeconds),
          'listenedDuration': max(1, playedSeconds),
          'breakSecond': max(0, breakSecond),
          if (token != null && token.isNotEmpty) 'token': token,
          'device': 'web',
          'sign': sign,
        },
        formEncoded: true,
      );
      return _asInt(statRes['ret'], fallback: -1) == 0;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Discovery, Charts, Categories & Search
  // ---------------------------------------------------------------------------

  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylists({
    int limit = 18,
  }) async {
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/explore/guessYouLike?pageNum=1&pageSize=$limit',
      );
      final list =
          (json['data'] as Map<String, dynamic>?)?['recommendInfoList']
              as List?;
      if (list != null && list.isNotEmpty) {
        final mapped = list
            .whereType<Map<String, dynamic>>()
            .map(_summaryFromExploreRow)
            .where((a) => a.id > 0)
            .take(limit)
            .toList();
        if (mapped.isNotEmpty) return mapped;
      }
    } catch (_) {}

    if (hasCustomApi) {
      try {
        final json = await _getCustomApi('/recommend/albums', {
          'limit': '$limit',
        });
        final list = json['result'] as List? ?? json['albums'] as List?;
        if (list != null) {
          return list
              .whereType<Map<String, dynamic>>()
              .map(_summaryFromExploreRow)
              .toList();
        }
      } catch (_) {}
    }

    return fetchCategoryPlaylists(category: '有声书', limit: limit);
  }

  @override
  Future<List<Track>> fetchRecommendedSongs({int limit = 24}) async {
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/explore/getDailyListen',
      );
      final categories =
          (json['data'] as Map<String, dynamic>?)?['dailyListenCategoryList']
              as List?;
      if (categories != null && categories.isNotEmpty) {
        final tracks = <Track>[];
        for (final cat in categories.whereType<Map<String, dynamic>>()) {
          final items = cat['trackList'] as List? ?? cat['tracks'] as List?;
          if (items != null) {
            for (final item in items.whereType<Map<String, dynamic>>()) {
              final parsed = _trackFromGenericMap(item);
              if (parsed.id > 0) tracks.add(parsed);
            }
          }
        }
        if (tracks.isNotEmpty) return tracks.take(limit).toList();
      }
    } catch (_) {}

    // Fetch rich featured spoken episodes across popular topics via searchwsa
    try {
      final bundle = await _searchWsa('经典故事 播客 相声', rows: limit);
      if (bundle.tracks.isNotEmpty) {
        return bundle.tracks.take(limit).toList();
      }
    } catch (_) {}

    return const [];
  }

  @override
  Future<List<Track>> fetchDailyRecommendedSongs() =>
      fetchRecommendedSongs(limit: 21);

  @override
  Future<List<PlaylistSummary>> fetchToplists() async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://m.ximalaya.com/m-revision/page/rank/queryRank?clusterCode=rise&categoryCode=all',
            ),
            headers: {
              'User-Agent': _desktopUserAgent,
              'Referer': 'https://m.ximalaya.com/',
            },
          )
          .timeout(const Duration(seconds: 10));
      final json = await _decodeJson(resp.bodyBytes);
      final list =
          (json['data'] as Map<String, dynamic>?)?['rankModuleInfoList']
              as List?;
      if (list != null && list.isNotEmpty) {
        final out = <PlaylistSummary>[];
        for (final row in list.whereType<Map<String, dynamic>>()) {
          final info = row['albumInfo'] as Map<String, dynamic>? ?? row;
          final stat = row['statCountInfo'] as Map<String, dynamic>?;
          final anchor = row['anchorInfo'] as Map<String, dynamic>?;
          final id = _asInt(info['id'] ?? row['id']);
          if (id <= 0) continue;
          out.add(
            PlaylistSummary(
              id: id,
              name: (info['title'] ?? '热门榜单专辑').toString(),
              coverUrl: normalizeXimalayaImage(
                info['cover'] ?? info['albumCoverPath'],
              ),
              trackCount: _asInt(
                stat?['trackCount'] ?? info['trackCount'] ?? row['trackCount'],
              ),
              playCount: _asInt(stat?['playCount'] ?? info['playCount']),
              creatorName: anchor?['nickName']?.toString() ??
                  info['anchorName']?.toString(),
              description:
                  (info['salePoint'] ?? info['shortIntro'])?.toString(),
              isChart: true,
              isAlbum: true,
              platform: MusicPlatformId.ximalaya,
            ),
          );
        }
        if (out.isNotEmpty) return out;
      }
    } catch (_) {}

    return fetchCategoryPlaylists(category: '有声书', limit: 16);
  }

  @override
  Future<List<String>> fetchHotSearchKeywords() async {
    try {
      final json = await _getWebJson(
        'https://search.ximalaya.com/hotWordBillboard/list/2.0?categoryId=-1&size=12',
        signed: false,
      );
      final list = json['hotWordResultList'] as List?;
      if (list != null && list.isNotEmpty) {
        final words = list
            .whereType<Map<String, dynamic>>()
            .map((e) => (e['word'] ?? e['display_word'] ?? '').toString().trim())
            .where((w) => w.isNotEmpty)
            .toList();
        if (words.isNotEmpty) return words;
      }
    } catch (_) {}

    return const [
      '三体',
      '郭德纲',
      '明朝那些事儿',
      '凡人修仙传',
      '盗墓笔记',
      '故事FM',
      '忽左忽右',
      '罗翔说刑法',
    ];
  }

  @override
  Future<List<PlaylistSummary>> fetchCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
  }) async {
    if (category == '全部') {
      final rec = await fetchRecommendedPlaylists(limit: limit);
      if (rec.isNotEmpty) return rec;
    }

    final catId = _categoryIds[category];
    final page = (offset ~/ max(1, limit)) + 1;
    if (catId != null) {
      try {
        final json = await _getWebJson(
          'https://www.ximalaya.com/revision/category/v2/albums?pageNum=$page&pageSize=$limit&sort=1&categoryId=$catId',
        );
        final albums =
            (json['data'] as Map<String, dynamic>?)?['albums'] as List?;
        if (albums != null && albums.isNotEmpty) {
          final mapped = albums
              .whereType<Map<String, dynamic>>()
              .map(_summaryFromExploreRow)
              .where((a) => a.id > 0)
              .toList();
          if (mapped.isNotEmpty) return mapped;
        }
      } catch (_) {}
    }

    // Fallback via searchwsa for topics like 播客 / 悬疑 or when category endpoint is empty
    try {
      final bundle = await _searchWsa(
        category == '全部' ? '热门有声书' : category,
        rows: limit,
        page: page,
      );
      if (bundle.playlists.isNotEmpty) return bundle.playlists;
    } catch (_) {}
    return const [];
  }

  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const SearchResultBundle();
    final page = (offset ~/ max(1, limit)) + 1;

    try {
      final wsa = await _searchWsa(trimmed, rows: limit, page: page);
      if (wsa.playlists.isNotEmpty || wsa.tracks.isNotEmpty) {
        return wsa;
      }
    } catch (_) {}

    // Fallback to web revision search
    try {
      final encoded = Uri.encodeQueryComponent(trimmed);
      final results = await Future.wait([
        _getWebJson(
          'https://www.ximalaya.com/revision/search?core=album&kw=$encoded&page=$page&rows=$limit',
        ),
        _getWebJson(
          'https://www.ximalaya.com/revision/search?core=track&kw=$encoded&page=$page&rows=$limit',
        ),
      ]);
      final albumDocs =
          (((results[0]['data'] as Map?)?['result'] as Map?)?['response']
                  as Map?)?['docs']
              as List? ??
          const [];
      final trackDocs =
          (((results[1]['data'] as Map?)?['result'] as Map?)?['response']
                  as Map?)?['docs']
              as List? ??
          const [];

      final playlists = albumDocs
          .whereType<Map<String, dynamic>>()
          .map(_summaryFromSearchAlbumDoc)
          .where((a) => a.id > 0)
          .toList();
      final albums = playlists
          .map(
            (p) => AlbumRef(
              id: p.id,
              name: p.name,
              coverUrl: p.coverUrl,
              artistName: p.creatorName,
              size: p.trackCount,
              platform: MusicPlatformId.ximalaya,
            ),
          )
          .toList();
      final tracks = trackDocs
          .whereType<Map<String, dynamic>>()
          .map(_trackFromSearchDoc)
          .where((t) => t.id > 0)
          .toList();

      return SearchResultBundle(
        tracks: tracks,
        playlists: playlists,
        albums: albums,
      );
    } catch (_) {
      if (hasCustomApi) {
        final json = await _getCustomApi('/search', {
          'keywords': trimmed,
          'limit': '$limit',
          'offset': '$offset',
        });
        final rawTracks = json['tracks'] as List? ?? const [];
        final rawAlbums = json['albums'] as List? ?? const [];
        final playlists = rawAlbums
            .whereType<Map<String, dynamic>>()
            .map(_summaryFromSearchAlbumDoc)
            .toList();
        return SearchResultBundle(
          playlists: playlists,
          tracks: rawTracks
              .whereType<Map<String, dynamic>>()
              .map(_trackFromSearchDoc)
              .toList(),
        );
      }
      rethrow;
    }
  }

  Future<SearchResultBundle> _searchWsa(
    String keyword, {
    int rows = 30,
    int page = 1,
  }) async {
    final uri = Uri.https('searchwsa.ximalaya.com', '/front/v1', {
      'appid': '0',
      'condition': 'relation',
      'core': 'all',
      'device': 'iPhone',
      'kw': keyword,
      'live': 'false',
      'needSemantic': 'true',
      'paidFilter': 'false',
      'page': '$page',
      'rows': '$rows',
      'spellchecker': 'true',
      'version': '9.1.72',
    });
    final resp = await _http
        .get(uri, headers: {'User-Agent': _mobileAppUserAgent})
        .timeout(const Duration(seconds: 10));
    final json = await _decodeJson(resp.bodyBytes);
    final albumDocs =
        (json['album'] as Map<String, dynamic>?)?['docs'] as List? ?? const [];
    final trackDocs =
        (json['track'] as Map<String, dynamic>?)?['docs'] as List? ?? const [];

    final playlists = albumDocs
        .whereType<Map<String, dynamic>>()
        .map(_summaryFromSearchAlbumDoc)
        .where((a) => a.id > 0)
        .toList();
    final albums = playlists
        .map(
          (p) => AlbumRef(
            id: p.id,
            name: p.name,
            coverUrl: p.coverUrl,
            artistName: p.creatorName,
            size: p.trackCount,
            platform: MusicPlatformId.ximalaya,
          ),
        )
        .toList();
    final tracks = trackDocs
        .whereType<Map<String, dynamic>>()
        .map(_trackFromSearchDoc)
        .where((t) => t.id > 0)
        .toList();

    return SearchResultBundle(
      tracks: tracks,
      playlists: playlists,
      albums: albums,
    );
  }

  // ---------------------------------------------------------------------------
  // Album Details & Paginated Multi-Episode Lists
  // ---------------------------------------------------------------------------

  @override
  Future<CollectionDetailData> fetchPlaylistDetail(int playlistId) =>
      fetchAlbumPage(playlistId);

  @override
  Future<CollectionDetailData> fetchAlbumDetail(int albumId) =>
      fetchAlbumPage(albumId);

  @override
  Future<CollectionDetailData> fetchAlbumPage(
    int albumId, {
    int page = 1,
    int pageSize = 30,
    bool ascending = true,
  }) async {
    final referer = 'https://www.ximalaya.com/album/$albumId';
    final sort = ascending ? 0 : 1;

    final albumJson = await _getWebJson(
      'https://www.ximalaya.com/revision/album?albumId=$albumId',
      referer: referer,
    );
    final data = albumJson['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception('专辑详情加载失败 (${albumJson['msg'] ?? albumJson['ret']})');
    }

    final mainInfo = data['mainInfo'] as Map<String, dynamic>? ?? const {};
    final anchorInfo = data['anchorInfo'] as Map<String, dynamic>? ?? const {};
    final tracksInfo = data['tracksInfo'] as Map<String, dynamic>? ?? const {};

    final title = (mainInfo['albumTitle'] ?? '喜马拉雅专辑').toString();
    final cover = normalizeXimalayaImage(mainInfo['cover']);
    final anchorName = (anchorInfo['anchorName'] ?? '喜马拉雅主播').toString();
    final anchorId = _asInt(anchorInfo['anchorId']);
    final rawDesc =
        (mainInfo['shortIntro'] ?? mainInfo['richIntro'] ?? '').toString();
    final cleanDesc = _stripHtml(rawDesc);
    final isSubscribed = mainInfo['isSubscribe'] == true;
    final albumIsVip =
        _asInt(mainInfo['vipType']) > 0 ||
        _asInt(mainInfo['ximiVipFreeType']) > 0;
    final albumIsPaid = mainInfo['isPaid'] == true;

    int totalCount = _asInt(tracksInfo['trackTotalCount']);
    int? lastPlayTrackId = _asNullableInt(tracksInfo['lastPlayTrackId']);
    if (lastPlayTrackId != null && lastPlayTrackId <= 0) {
      lastPlayTrackId = null;
    }

    List<dynamic> rawTracks;
    final inlineSort = _asInt(tracksInfo['sort']);
    final inlinePage = _asInt(tracksInfo['pageNum'], fallback: 1);
    final inlineTracks = tracksInfo['tracks'] as List?;
    if (page == 1 &&
        inlinePage == 1 &&
        inlineSort == sort &&
        inlineTracks != null &&
        inlineTracks.isNotEmpty) {
      rawTracks = inlineTracks;
    } else {
      final listJson = await _getWebJson(
        'https://www.ximalaya.com/revision/album/getTracksList?albumId=$albumId&pageNum=$page&sort=$sort&pageSize=$pageSize',
        referer: referer,
      );
      final listData = listJson['data'] as Map<String, dynamic>? ?? const {};
      totalCount = max(totalCount, _asInt(listData['trackTotalCount']));
      rawTracks = listData['tracks'] as List? ?? const [];
    }

    final tracks = rawTracks
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => _trackFromAlbumRow(
            row,
            albumId: albumId,
            albumTitle: title,
            albumCover: cover,
            anchorId: anchorId,
            anchorName: anchorName,
            albumIsPaid: albumIsPaid,
            albumIsVip: albumIsVip,
            albumIntro: cleanDesc,
          ),
        )
        .where((t) => t.id > 0)
        .toList();

    final effectiveTotal = totalCount > 0 ? totalCount : tracks.length;
    final subParts = <String>[
      if (anchorName.isNotEmpty) anchorName,
      if (effectiveTotal > 0) '共 $effectiveTotal 集',
    ];

    return CollectionDetailData(
      id: albumId,
      title: title,
      subtitle: subParts.isEmpty ? '喜马拉雅专辑' : subParts.join(' · '),
      coverUrl: cover ?? tracks.firstOrNull?.coverUrl,
      description: cleanDesc,
      tracks: tracks,
      isAlbum: true,
      platform: MusicPlatformId.ximalaya,
      totalTrackCount: effectiveTotal,
      pageNum: page,
      pageSize: pageSize,
      ascending: ascending,
      isSubscribed: hasLoginCookie ? isSubscribed : null,
      lastPlayTrackId: lastPlayTrackId,
    );
  }

  // ---------------------------------------------------------------------------
  // Audio Stream Resolution, Plain-Text Intro & Hot Comments
  // ---------------------------------------------------------------------------

  @override
  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  }) async {
    final ts = await _serverTimeMs();
    final qualityParam = preferredQuality == AudioQualityLevel.standard ? 1 : 2;
    Map<String, dynamic> json;
    try {
      json = await _getWebJson(
        'https://www.ximalaya.com/mobile-playpage/track/v3/baseInfo/$ts?device=web&trackId=${track.id}&trackQualityLevel=$qualityParam',
        referer: 'https://www.ximalaya.com/sound/${track.id}',
      );
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/track/url', {
        'id': '${track.id}',
        'quality': preferredQuality.level,
      });
    }

    final trackInfo = json['trackInfo'] as Map<String, dynamic>? ?? json;
    _rememberIntro(track.id, trackInfo['intro'] ?? trackInfo['richIntro']);

    final isPaid = trackInfo['isPaid'] == true;
    final isFree = trackInfo['isFree'] == true;
    final isAuthorized = trackInfo['isAuthorized'] == true;
    final isVipFree = trackInfo['isVipFree'] == true;
    final durationSec = _asInt(
      trackInfo['duration'],
      fallback: track.durationMs ~/ 1000,
    );
    final sampleSec = _asInt(trackInfo['sampleDuration']);

    final rawUrls = trackInfo['playUrlList'] as List? ?? const [];
    final candidates = <_DecodedXmStream>[];
    for (final item in rawUrls.whereType<Map<String, dynamic>>()) {
      final type = (item['type'] ?? '').toString().toUpperCase();
      final rawUrl = item['url']?.toString();
      final decrypted = (rawUrl != null && rawUrl.startsWith('https://'))
          ? rawUrl
          : XimalayaCrypto.decryptPlayUrl(rawUrl);
      if (decrypted == null || decrypted.isEmpty) continue;
      candidates.add(
        _DecodedXmStream.fromType(
          url: decrypted,
          type: type,
          sizeBytes: _asInt(item['fileSize']),
          explicitBitrate: _asInt(item['bitrate']),
        ),
      );
    }

    // Fallback check for mpay `seed` + `fileId` + `ep` payloads
    if (candidates.isEmpty &&
        trackInfo['fileId'] != null &&
        trackInfo['seed'] != null &&
        trackInfo['ep'] != null) {
      final mpayUrl = XimalayaCrypto.buildMpayStreamUrl(
        domain: (trackInfo['domain'] ?? 'https://audiopay.cos.tx.xmcdn.com')
            .toString(),
        fileId: trackInfo['fileId'].toString(),
        seed: _asInt(trackInfo['seed']),
        ep: trackInfo['ep'].toString(),
        apiVersion: (trackInfo['apiVersion'] ?? '1.0.0').toString(),
      );
      if (mpayUrl != null) {
        candidates.add(
          _DecodedXmStream(
            url: mpayUrl,
            quality: AudioQualityLevel.higher,
            bitrate: 64000,
            format: 'm4a',
            sizeBytes: _asInt(trackInfo['totalLength']),
            badge: '较高 64k',
          ),
        );
      }
    }

    if (candidates.isEmpty) {
      if (isPaid && !isFree && !isAuthorized) {
        return SongStreamInfo(
          url: '',
          quality: preferredQuality,
          isLocked: true,
          lockReason: hasLoginCookie
              ? (isVipFree ? '该分集需开通喜马拉雅 VIP 会员' : '该分集为付费内容，需在喜马拉雅购买后收听')
              : '该分集为 VIP/付费内容，请先登录喜马拉雅账号',
        );
      }
      return null;
    }

    final chosen = _pickStreamForQuality(candidates, preferredQuality);
    final urlDuration = int.tryParse(
      Uri.tryParse(chosen.url)?.queryParameters['duration'] ?? '',
    );
    final isTrial =
        isPaid &&
        !isFree &&
        !isAuthorized &&
        ((sampleSec > 0 && (durationSec <= 0 || sampleSec < durationSec)) ||
            (urlDuration != null &&
                durationSec > 0 &&
                urlDuration + 5 < durationSec));

    return SongStreamInfo(
      url: chosen.url,
      quality: chosen.quality,
      bitrate: chosen.bitrate,
      format: chosen.format,
      sizeBytes: chosen.sizeBytes,
      isTrial: isTrial,
      customBadge: isTrial ? '${chosen.badge} · 试听' : chosen.badge,
    );
  }

  static _DecodedXmStream _pickStreamForQuality(
    List<_DecodedXmStream> list,
    AudioQualityLevel target,
  ) {
    final sorted = [...list]..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    return switch (target) {
      AudioQualityLevel.hires ||
      AudioQualityLevel.lossless ||
      AudioQualityLevel.exhigh => sorted.first,
      AudioQualityLevel.higher => sorted.firstWhere(
        (s) => s.bitrate >= 48000 && s.bitrate <= 96000,
        orElse: () => sorted.first,
      ),
      AudioQualityLevel.standard => sorted.last,
    };
  }

  @override
  Future<ParsedLyrics> fetchLyrics(
    Track track, {
    bool preferAmllTtml = true,
  }) async {
    final cached = _introCache[track.id] ?? track.intro;
    if (cached != null && cached.trim().isNotEmpty) {
      return LyricsParser.parsePlainIntro(cached);
    }

    try {
      final ts = await _serverTimeMs();
      final json = await _getWebJson(
        'https://www.ximalaya.com/mobile-playpage/track/v3/baseInfo/$ts?device=web&trackId=${track.id}&trackQualityLevel=1',
        referer: 'https://www.ximalaya.com/sound/${track.id}',
      );
      final info = json['trackInfo'] as Map<String, dynamic>?;
      final raw = (info?['intro'] ?? info?['richIntro'] ?? '').toString();
      _rememberIntro(track.id, raw);
      final parsed = LyricsParser.parsePlainIntro(raw);
      if (!parsed.isEmpty) return parsed;
    } catch (_) {}

    return LyricsParser.parsePlainIntro(track.intro);
  }

  @override
  Future<List<SongComment>> fetchHotComments(
    int songId, {
    int limit = 25,
  }) async {
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/comment/queryComments?trackId=$songId&page=1&pageSize=$limit',
        referer: 'https://www.ximalaya.com/sound/$songId',
      );
      final list =
          (json['data'] as Map<String, dynamic>?)?['comments'] as List?;
      if (list != null && list.isNotEmpty) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(_commentFromJson)
            .where((c) => c.content.isNotEmpty)
            .toList();
      }
    } catch (_) {}

    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://m.ximalaya.com/m-revision/common/track/queryTrackCommentsByPage?trackId=$songId&page=1&pageSize=$limit',
            ),
            headers: {
              'User-Agent': _desktopUserAgent,
              'Referer': 'https://m.ximalaya.com/',
            },
          )
          .timeout(const Duration(seconds: 10));
      final json = await _decodeJson(resp.bodyBytes);
      final list =
          (json['data'] as Map<String, dynamic>?)?['comments'] as List?;
      if (list != null) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(_commentFromJson)
            .where((c) => c.content.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  // ---------------------------------------------------------------------------
  // JSON Mappers
  // ---------------------------------------------------------------------------

  PlaylistSummary _summaryFromExploreRow(Map<String, dynamic> row) {
    final id = _asInt(row['albumId'] ?? row['id']);
    final isPaid = row['isPaid'] == true;
    final isVip =
        _asInt(row['vipFreeType']) > 0 ||
        _asInt(row['vipType']) > 0 ||
        row['isVipFree'] == true;
    return PlaylistSummary(
      id: id,
      name: _stripHtml(
        (row['albumTitle'] ?? row['title'] ?? '喜马拉雅专辑').toString(),
      ),
      coverUrl: normalizeXimalayaImage(
        row['albumCoverPath'] ?? row['coverPath'] ?? row['cover'],
      ),
      trackCount: _asInt(row['albumTrackCount'] ?? row['tracks'] ?? row['trackCount']),
      playCount: _asInt(row['albumPlayCount'] ?? row['playCount'] ?? row['play']),
      creatorName: (row['albumUserNickName'] ?? row['nickname'] ?? row['anchorName'])
          ?.toString(),
      description: _stripHtml((row['intro'] ?? '').toString()),
      isAlbum: true,
      isPaid: isPaid,
      isVip: isVip,
      platform: MusicPlatformId.ximalaya,
    );
  }

  PlaylistSummary _summaryFromSubscribedRow(Map<String, dynamic> row) {
    final anchor = row['anchor'] as Map<String, dynamic>?;
    return PlaylistSummary(
      id: _asInt(row['id'] ?? row['albumId']),
      name: _stripHtml((row['title'] ?? row['albumTitle'] ?? '订阅专辑').toString()),
      coverUrl: normalizeXimalayaImage(
        row['coverPath'] ?? row['cover'] ?? row['albumCoverPath'],
      ),
      trackCount: _asInt(row['trackCount'] ?? row['tracks']),
      creatorName:
          (anchor?['anchorNickName'] ?? row['nickname'] ?? row['anchorName'])
              ?.toString(),
      description: _stripHtml((row['description'] ?? row['intro'] ?? '').toString()),
      isAlbum: true,
      isPaid: row['isPaid'] == true,
      isVip: _asInt(row['vipType']) > 0,
      platform: MusicPlatformId.ximalaya,
    );
  }

  PlaylistSummary _summaryFromSearchAlbumDoc(Map<String, dynamic> doc) {
    return PlaylistSummary(
      id: _asInt(doc['id'] ?? doc['albumId']),
      name: _stripHtml((doc['title'] ?? doc['albumTitle'] ?? '未知专辑').toString()),
      coverUrl: normalizeXimalayaImage(
        doc['cover_path'] ?? doc['coverPath'] ?? doc['cover'],
      ),
      trackCount: _asInt(doc['tracks'] ?? doc['trackCount']),
      playCount: _asInt(doc['play'] ?? doc['playCount']),
      creatorName: (doc['nickname'] ?? doc['anchorName'])?.toString(),
      description: _stripHtml(
        (doc['intro'] ?? doc['custom_title'] ?? '').toString(),
      ),
      isAlbum: true,
      isPaid: doc['is_paid'] == true || doc['isPaid'] == true,
      isVip: doc['isVipFree'] == true || _asInt(doc['vipFreeType']) > 0,
      platform: MusicPlatformId.ximalaya,
    );
  }

  Track _trackFromSearchDoc(Map<String, dynamic> doc) {
    final id = _asInt(doc['id'] ?? doc['trackId']);
    final durationSec = _asDouble(doc['duration']);
    final albumId = _asInt(doc['album_id'] ?? doc['albumId']);
    final albumTitle = _stripHtml(
      (doc['album_title'] ?? doc['albumTitle'] ?? '喜马拉雅').toString(),
    );
    final nick = (doc['nickname'] ?? doc['anchorName'] ?? '喜马拉雅主播').toString();
    final cover = normalizeXimalayaImage(
      doc['cover_path'] ??
          doc['album_cover_path'] ??
          doc['coverPath'] ??
          doc['coverSmall'],
    );
    final isPaid = doc['is_paid'] == true || doc['isPaid'] == true;
    return Track(
      id: id,
      name: _stripHtml((doc['title'] ?? '未知声音').toString()),
      artists: [ArtistRef(id: _asInt(doc['uid']), name: nick)],
      album: AlbumRef(
        id: albumId,
        name: albumTitle,
        coverUrl: cover,
        artistName: nick,
        platform: MusicPlatformId.ximalaya,
      ),
      durationMs: (durationSec * 1000).round(),
      platform: MusicPlatformId.ximalaya,
      isPaid: isPaid,
      isFree: !isPaid || doc['is_free'] == true,
    );
  }

  Track _trackFromGenericMap(Map<String, dynamic> row) {
    final id = _asInt(row['trackId'] ?? row['id']);
    final nick =
        (row['anchorName'] ?? row['nickname'] ?? '喜马拉雅主播').toString();
    final cover = normalizeXimalayaImage(
      row['coverLarge'] ??
          row['albumCoverPath'] ??
          row['coverPath'] ??
          row['coverSmall'],
    );
    final isPaid = row['isPaid'] == true;
    return Track(
      id: id,
      name: _stripHtml((row['title'] ?? '未知声音').toString()),
      artists: [ArtistRef(id: _asInt(row['anchorId'] ?? row['uid']), name: nick)],
      album: AlbumRef(
        id: _asInt(row['albumId']),
        name: _stripHtml((row['albumTitle'] ?? '精选节目').toString()),
        coverUrl: cover,
        artistName: nick,
        platform: MusicPlatformId.ximalaya,
      ),
      durationMs: _asInt(row['duration'] ?? row['length']) * 1000,
      platform: MusicPlatformId.ximalaya,
      isPaid: isPaid,
      isFree: !isPaid || row['isFree'] == true,
      intro: row['intro']?.toString(),
    );
  }

  Track _trackFromAlbumRow(
    Map<String, dynamic> row, {
    required int albumId,
    required String albumTitle,
    required String? albumCover,
    required int anchorId,
    required String anchorName,
    required bool albumIsPaid,
    required bool albumIsVip,
    required String albumIntro,
  }) {
    final id = _asInt(row['trackId'] ?? row['id']);
    final rowPaid = row['isPaid'] == true;
    final tag = _asInt(row['tag']);
    final isVipFree =
        _asInt(row['ximiVipFreeType']) > 0 || (rowPaid && albumIsVip);
    final isPaid = rowPaid || tag == 2 || (albumIsPaid && tag != 1 && !row.containsKey('isPaid'));
    // In /revision/album tracks: free tracks inside a paid album have `isPaid: false` or `tag == 0/1`.
    final isFree = !rowPaid;
    final breakSec = _asNullableInt(row['breakSecond']);
    return Track(
      id: id,
      name: _stripHtml((row['title'] ?? '第 ${_asInt(row['index'])} 集').toString()),
      artists: [
        ArtistRef(
          id: _asInt(row['anchorId'], fallback: anchorId),
          name: (row['anchorName'] ?? anchorName).toString(),
        ),
      ],
      album: AlbumRef(
        id: albumId,
        name: albumTitle,
        coverUrl:
            normalizeXimalayaImage(row['albumCoverPath']) ?? albumCover,
        artistName: anchorName,
        platform: MusicPlatformId.ximalaya,
      ),
      durationMs: _asInt(row['duration'] ?? row['length']) * 1000,
      platform: MusicPlatformId.ximalaya,
      orderNo: _asNullableInt(row['index']),
      isPaid: isPaid,
      isFree: isFree,
      isVipFree: isVipFree,
      intro: albumIntro.isNotEmpty ? albumIntro : null,
      breakSecond: (breakSec != null && breakSec > 0) ? breakSec : null,
    );
  }

  SongComment _commentFromJson(Map<String, dynamic> row) {
    var timeText = (row['createAt'] ?? '').toString().trim();
    if (timeText.isEmpty) {
      final ts = _asInt(row['commentTime'] ?? row['createdAt']);
      if (ts > 0) {
        final dt = DateTime.fromMillisecondsSinceEpoch(ts);
        timeText =
            '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      }
    }
    return SongComment(
      id: _asInt(row['id']),
      content: _stripHtml((row['content'] ?? '').toString()),
      userName: (row['nickname'] ?? '喜马拉雅听友').toString(),
      avatarUrl: normalizeXimalayaImage(row['smallHeader']),
      likedCount: _asInt(row['likes']),
      timeText: timeText,
    );
  }

  static String _stripHtml(String input) {
    if (input.isEmpty) return '';
    return input
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

class _DecodedXmStream {
  const _DecodedXmStream({
    required this.url,
    required this.quality,
    required this.bitrate,
    required this.format,
    required this.sizeBytes,
    required this.badge,
  });

  final String url;
  final AudioQualityLevel quality;
  final int bitrate;
  final String format;
  final int sizeBytes;
  final String badge;

  factory _DecodedXmStream.fromType({
    required String url,
    required String type,
    required int sizeBytes,
    required int explicitBitrate,
  }) {
    if (type.contains('128')) {
      return _DecodedXmStream(
        url: url,
        quality: AudioQualityLevel.exhigh,
        bitrate: explicitBitrate > 0 ? explicitBitrate * 1000 : 128000,
        format: type.contains('M4A') ? 'm4a' : 'mp3',
        sizeBytes: sizeBytes,
        badge: '高清 128k',
      );
    }
    if (type.contains('64')) {
      return _DecodedXmStream(
        url: url,
        quality: AudioQualityLevel.higher,
        bitrate: explicitBitrate > 0 ? explicitBitrate * 1000 : 64000,
        format: type.contains('MP3') ? 'mp3' : 'm4a',
        sizeBytes: sizeBytes,
        badge: '较高 64k',
      );
    }
    return _DecodedXmStream(
      url: url,
      quality: AudioQualityLevel.standard,
      bitrate: explicitBitrate > 0 ? explicitBitrate * 1000 : 32000,
      format: type.contains('MP3')
          ? 'mp3'
          : (type.contains('AAC') ? 'aac' : 'm4a'),
      sizeBytes: sizeBytes,
      badge: '标准 32k',
    );
  }
}

int _asInt(Object? v, {int fallback = 0}) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

int? _asNullableInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

double _asDouble(Object? v) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}
