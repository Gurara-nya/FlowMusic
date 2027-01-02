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
    this.periodGroup = 'earlier',
    this.orderNo,
    this.isPaid = false,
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

  /// 'today', 'yesterday', or 'earlier'
  final String periodGroup;
  final int? orderNo;
  final bool isPaid;

  String get periodLabel => switch (periodGroup) {
    'today' => '今天',
    'yesterday' => '昨天',
    _ => '更早',
  };

  double get ratio =>
      durationSec <= 0 ? 0.0 : (breakSecond / durationSec).clamp(0.0, 1.0);

  bool get completed => durationSec > 20 && breakSecond >= durationSec - 5;

  String get formattedBreakPosition => formatClockSeconds(breakSecond);

  Duration get resumePosition {
    if (completed || breakSecond < 3) return Duration.zero;
    return Duration(seconds: breakSecond);
  }

  Track toTrack() => Track(
    id: trackId,
    name: trackTitle,
    artists: [ArtistRef(id: 0, name: anchorName)],
    album: AlbumRef(
      id: albumId,
      name: albumTitle,
      coverUrl: coverUrl,
      artistName: anchorName,
      platform: MusicPlatformId.ximalaya,
    ),
    durationMs: max(0, durationSec) * 1000,
    platform: MusicPlatformId.ximalaya,
    orderNo: orderNo,
    isPaid: isPaid,
    isFree: !isPaid,
    breakSecond: breakSecond > 0 ? breakSecond : null,
  );

  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'albumId': albumId,
    'trackTitle': trackTitle,
    'albumTitle': albumTitle,
    'anchorName': anchorName,
    'durationSec': durationSec,
    'breakSecond': breakSecond,
    'updatedAtMs': updatedAtMs,
    if (coverUrl != null) 'coverUrl': coverUrl,
    'periodGroup': periodGroup,
    if (orderNo != null) 'orderNo': orderNo,
    if (isPaid) 'isPaid': true,
  };

  factory XimalayaCloudHistoryEntry.fromJson(Map<String, dynamic> json) {
    return XimalayaCloudHistoryEntry(
      trackId: (json['trackId'] as num?)?.toInt() ?? 0,
      albumId: (json['albumId'] as num?)?.toInt() ?? 0,
      trackTitle: (json['trackTitle'] ?? '').toString(),
      albumTitle: (json['albumTitle'] ?? '').toString(),
      anchorName: (json['anchorName'] ?? '喜马拉雅').toString(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      breakSecond: (json['breakSecond'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      coverUrl: normalizeXimalayaImage(json['coverUrl']),
      periodGroup: (json['periodGroup'] ?? 'earlier').toString(),
      orderNo: (json['orderNo'] as num?)?.toInt(),
      isPaid: json['isPaid'] == true,
    );
  }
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
    '广播剧',
    '相声评书',
    '历史',
    '人文',
    '悬疑',
    '商业财经',
    'IT科技',
    '个人成长',
    '情感生活',
    '儿童',
    '播客',
    '影视',
    '娱乐',
    '二次元',
    '外语',
    '戏曲',
    '健康养生',
    '法律课堂',
    '头条',
    '段子',
    '粤语',
    '旅游',
  ];

  static const Map<String, int> _categoryIds = {
    '头条': 1,
    '音乐': 2,
    '有声书': 3,
    '娱乐': 4,
    '外语': 5,
    '儿童': 6,
    '健康养生': 7,
    '商业财经': 8,
    '历史': 9,
    '情感': 10,
    '情感生活': 10,
    '相声': 12,
    '相声评书': 12,
    '个人成长': 13,
    '广播剧': 15,
    '戏曲': 16,
    '教育培训': 17,
    '科技': 18,
    'IT科技': 18,
    '汽车': 21,
    '旅游': 22,
    '影视': 23,
    '二次元': 24,
    '时尚生活': 31,
    '人文': 39,
    '粤语': 44,
    '段子': 48,
    '法律课堂': 50,
  };

  static const Map<String, String> _categoryPinyins = {
    '头条': 'toutiao',
    '音乐': 'yinyue',
    '有声书': 'youshengshu',
    '娱乐': 'yule',
    '外语': 'waiyu',
    '儿童': 'ertong',
    '健康养生': 'jiankang',
    '商业财经': 'shangye',
    '历史': 'lishi',
    '情感': 'qinggan',
    '情感生活': 'qinggan',
    '相声': 'xiangsheng',
    '相声评书': 'xiangsheng',
    '个人成长': 'gerenchengzhang',
    '广播剧': 'guangbojv',
    '戏曲': 'xiqu',
    '教育培训': 'jiaoyupeixun',
    '科技': 'keji',
    'IT科技': 'keji',
    '汽车': 'qiche',
    '旅游': 'lvyou',
    '影视': 'yingshi',
    '二次元': 'erciyuan',
    '时尚生活': 'shishang',
    '人文': 'renwen',
    '粤语': 'yueyu',
    '段子': 'duanzi',
    '法律课堂': 'falvketang',
  };

  static const List<(int, String)> categorySorts = [
    (1, '综合'),
    (2, '最新'),
    (3, '最热'),
  ];

  static const List<(String, String)> rankClusters = [
    ('hotplay', '热播榜'),
    ('rise', '飙升榜'),
    ('new', '新品榜'),
    ('free', '免费榜'),
  ];

  static const List<(String, String)> rankCategories = [
    ('all', '总榜'),
    ('youshengshu', '有声书'),
    ('xiangsheng', '相声评书'),
    ('renwen', '人文'),
    ('lishi', '历史'),
    ('guangbojv', '广播剧'),
    ('shangye', '商业财经'),
    ('ertong', '儿童'),
  ];

  static const List<(String, String)> searchConditions = [
    ('relation', '综合'),
    ('play', '最多播放'),
    ('recent', '最近更新'),
  ];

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
  final Map<int, String> _episodeRichIntroCache = {};
  final Map<(String, String), XimalayaCategoryMetadata> _categoryMetaCache = {};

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

  void _rememberIntro(int trackId, Object? rawIntro, {bool rich = false}) {
    if (trackId <= 0 || rawIntro == null) return;
    final s = rawIntro.toString().trim();
    if (s.isEmpty) return;
    if (rich) {
      if (_episodeRichIntroCache.length > 192) {
        _episodeRichIntroCache.remove(_episodeRichIntroCache.keys.first);
      }
      _episodeRichIntroCache[trackId] = s;
    }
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

  Future<List<XimalayaCloudHistoryEntry>> fetchCloudPlayHistory({
    int page = 1,
    int pageSize = 50,
  }) async {
    if (!hasLoginCookie) return const [];
    try {
      final url = page <= 1
          ? 'https://www.ximalaya.com/revision/track/history/listen'
          : 'https://www.ximalaya.com/revision/track/history/listen?pageNum=$page&pageSize=$pageSize';
      final json = await _getWebJson(
        url,
        referer: 'https://www.ximalaya.com/my/listened',
      );
      if (_asInt(json['ret']) != 200 || json['data'] is! Map<String, dynamic>) {
        return const [];
      }
      final data = json['data'] as Map<String, dynamic>;
      final seen = <int>{};
      final out = <XimalayaCloudHistoryEntry>[];

      void absorbBucket(Object? rawList, String periodGroup) {
        if (rawList is! List) return;
        for (final row in rawList.whereType<Map<String, dynamic>>()) {
          final trackId = _asInt(row['childId'] ?? row['trackId'] ?? row['id']);
          if (trackId <= 0 || !seen.add(trackId)) continue;
          final albumId = _asInt(row['itemId'] ?? row['albumId']);
          final breakSec = _asInt(row['breakSecond'] ?? row['playSecond']);
          final durSec = _asInt(row['length'] ?? row['duration']);
          out.add(
            XimalayaCloudHistoryEntry(
              trackId: trackId,
              albumId: albumId,
              trackTitle: _stripHtml(
                (row['childTitle'] ?? row['trackTitle'] ?? row['title'] ?? '有声单集')
                    .toString(),
              ),
              albumTitle: _stripHtml(
                (row['itemTitle'] ?? row['albumName'] ?? row['albumTitle'] ?? '喜马拉雅')
                    .toString(),
              ),
              anchorName: _stripHtml(
                (row['userName'] ?? row['anchorName'] ?? row['nickname'] ?? '喜马拉雅主播')
                    .toString(),
              ),
              durationSec: durSec,
              breakSecond: breakSec,
              updatedAtMs: _asInt(
                row['endedAt'] ?? row['startedAt'] ?? row['updatedAt'],
              ),
              coverUrl: normalizeXimalayaImage(
                row['itemCoverUrl'] ??
                    row['albumCoverUrl'] ??
                    row['trackCover'] ??
                    row['coverPath'],
              ),
              periodGroup: periodGroup,
              orderNo: _asNullableInt(row['orderNo'] ?? row['index']),
              isPaid: row['isPaid'] == true,
            ),
          );
        }
      }

      absorbBucket(data['today'], 'today');
      absorbBucket(data['yesterday'], 'yesterday');
      absorbBucket(data['earlier'], 'earlier');
      if (out.isEmpty) {
        absorbBucket(
          data['history'] ?? data['list'] ?? data['records'],
          'earlier',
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
  }) => fetchRecommendedPlaylistsPage(limit: limit, page: 1);

  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylistsPage({
    int limit = 18,
    int page = 1,
  }) async {
    final safePage = max(1, page);
    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/explore/guessYouLike?pageNum=$safePage&pageSize=$limit',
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
          'page': '$safePage',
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

    return fetchCategoryPlaylists(
      category: '有声书',
      limit: limit,
      offset: (safePage - 1) * limit,
    );
  }

  /// Fetches multi-channel curated recommendation shelves (`有声书`, `相声评书`,
  /// `人文`, `历史`, `儿童`, `情感生活`, `IT科技`) from Ximalaya's mobile index feed.
  Future<List<XimalayaHomeChannelSection>> fetchHomeCuratedChannels() async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://m.ximalaya.com/m-revision/page/index/queryIndexTabContent?moduleKey=tuijian',
            ),
            headers: {
              'User-Agent': _desktopUserAgent,
              'Referer': 'https://m.ximalaya.com/',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode >= 400) return const [];
      final json = await _decodeJson(resp.bodyBytes);
      final content =
          (json['data'] as Map<String, dynamic>?)?['moduleContent']
              as Map<String, dynamic>?;
      final rawRanks = content?['moduleRankDatas'] as List?;
      if (rawRanks == null || rawRanks.isEmpty) return const [];

      const titleToCategory = <String, String>{
        '有声书': '有声书',
        '相声': '相声评书',
        '相声评书': '相声评书',
        '儿童': '儿童',
        '人文': '人文',
        '历史': '历史',
        '情感': '情感生活',
        '情感生活': '情感生活',
        'IT科技': 'IT科技',
        '商业财经': '商业财经',
        '广播剧': '广播剧',
      };

      final sections = <XimalayaHomeChannelSection>[];
      for (final raw in rawRanks.whereType<Map<String, dynamic>>()) {
        final rawTitle = _stripHtml((raw['title'] ?? '').toString());
        if (rawTitle.isEmpty || rawTitle == '音乐') continue;
        final categoryName = titleToCategory[rawTitle] ?? rawTitle;
        final list =
            (raw['rankingContentInfoList']
                    as Map<String, dynamic>?)?['rankModuleInfoList']
                as List?;
        if (list == null || list.isEmpty) continue;
        final albums = <PlaylistSummary>[];
        for (final row in list.whereType<Map<String, dynamic>>()) {
          final parsed = _summaryFromRankRow(row, isChart: false);
          if (parsed != null) albums.add(parsed);
        }
        if (albums.isEmpty) continue;
        sections.add(
          XimalayaHomeChannelSection(
            title: '$categoryName精选',
            categoryName: categoryName,
            categoryId: _categoryIds[categoryName],
            albums: albums,
          ),
        );
      }
      return sections;
    } catch (_) {
      return const [];
    }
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
      final results = await Future.wait([
        fetchRankCluster('hotplay', limit: 12),
        fetchRankCluster('rise', limit: 12),
      ]);
      final seen = <int>{};
      final merged = <PlaylistSummary>[
        for (final list in results)
          for (final item in list)
            if (seen.add(item.id)) item,
      ];
      if (merged.isNotEmpty) return merged;
    } catch (_) {}

    return fetchCategoryPlaylists(category: '有声书', limit: 16);
  }

  Future<List<PlaylistSummary>> fetchRankCluster(
    String clusterCode, {
    String categoryCode = 'all',
    int limit = 24,
  }) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(
              'https://m.ximalaya.com/m-revision/page/rank/queryRank?clusterCode=$clusterCode&categoryCode=$categoryCode',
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
          final parsed = _summaryFromRankRow(row, isChart: true);
          if (parsed != null) out.add(parsed);
          if (out.length >= limit) break;
        }
        return out;
      }
    } catch (_) {}
    return const [];
  }

  PlaylistSummary? _summaryFromRankRow(
    Map<String, dynamic> row, {
    required bool isChart,
  }) {
    final info = row['albumInfo'] as Map<String, dynamic>? ?? row;
    final stat = row['statCountInfo'] as Map<String, dynamic>?;
    final anchor = row['anchorInfo'] as Map<String, dynamic>?;
    final id = _asInt(info['id'] ?? row['id']);
    if (id <= 0) return null;
    final isPaid = info['isPaid'] == true;
    final isVip =
        _asInt(info['vipType']) > 0 ||
        _asInt(info['vipFreeType']) > 0 ||
        info['isVipFree'] == true;
    return PlaylistSummary(
      id: id,
      name: _stripHtml((info['title'] ?? '热门榜单专辑').toString()),
      coverUrl: normalizeXimalayaImage(
        info['cover'] ?? info['albumCoverPath'],
      ),
      trackCount: _asInt(
        stat?['trackCount'] ?? info['trackCount'] ?? row['trackCount'],
      ),
      playCount: _asInt(stat?['playCount'] ?? info['playCount']),
      creatorName:
          anchor?['nickName']?.toString() ?? info['anchorName']?.toString(),
      anchorUid: _asNullableInt(anchor?['id'] ?? info['anchorUid']),
      description: _stripHtml(
        (info['salePoint'] ?? info['shortIntro'] ?? '').toString(),
      ),
      isFinished: _parseFinished(info['isFinished']),
      isPaid: isPaid,
      isVip: isVip,
      isChart: isChart,
      isAlbum: true,
      platform: MusicPlatformId.ximalaya,
    );
  }

  @override
  Future<List<String>> fetchHotSearchKeywords() =>
      fetchHotSearchKeywordsForCategory('全部');

  Future<List<String>> fetchHotSearchKeywordsForCategory(
    String category,
  ) async {
    final catId = category == '全部'
        ? -1
        : (category == '悬疑' ? 3 : (_categoryIds[category] ?? -1));
    try {
      final json = await _getWebJson(
        'https://search.ximalaya.com/hotWordBillboard/list/2.0?categoryId=$catId&size=12',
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

    if (catId != -1) {
      return fetchHotSearchKeywordsForCategory('全部');
    }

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

  (String? pinyin, String defaultSub) _resolveCategoryRoute(
    String category, {
    String subcategoryCode = '',
  }) {
    if (category == '悬疑') {
      return ('youshengshu', subcategoryCode.isEmpty ? 'reci232' : subcategoryCode);
    }
    final pinyin = _categoryPinyins[category];
    return (pinyin, subcategoryCode);
  }

  /// Fetches dynamic official 2nd-level subcategories, multi-dimensional
  /// book-finder filter groups (`是否完本`, `是否付费`, `播讲形式`, etc.),
  /// and channel hot words from `/revision/category/detailCategoryPageInfo`.
  Future<XimalayaCategoryMetadata?> fetchCategoryMetadata(
    String category, {
    String subcategoryCode = '',
  }) async {
    if (category == '全部') return null;
    final (pinyin, sub) = _resolveCategoryRoute(
      category,
      subcategoryCode: subcategoryCode,
    );
    if (pinyin == null) return null;

    final cacheKey = (pinyin, sub);
    final cached = _categoryMetaCache[cacheKey];
    if (cached != null) return cached;

    try {
      final json = await _getWebJson(
        'https://www.ximalaya.com/revision/category/detailCategoryPageInfo?category=$pinyin&subcategory=$sub',
      );
      final data = json['data'] as Map<String, dynamic>?;
      if (data == null) return null;

      final catMap = data['category'] as Map<String, dynamic>? ?? const {};
      final catId = _asInt(catMap['id'], fallback: _categoryIds[category] ?? 0);
      final displayName = _stripHtml(
        (catMap['displayName'] ?? category).toString(),
      );

      final rawSubs = data['subcategories'] as List? ?? const [];
      final seenSub = <String>{};
      final subcategories = <XimalayaSubcategory>[];
      for (final row in rawSubs.whereType<Map<String, dynamic>>()) {
        final code = (row['code'] ?? '').toString().trim();
        final label = _stripHtml(
          (row['displayValue'] ?? row['displayName'] ?? '').toString(),
        );
        if (code.isEmpty || label.isEmpty || !seenSub.add(code)) continue;
        subcategories.add(XimalayaSubcategory(code: code, displayName: label));
      }

      final rawMeta = data['metadata'] as List? ?? const [];
      final parsedGroups = <XimalayaFilterGroup>[];
      for (final g in rawMeta.whereType<Map<String, dynamic>>()) {
        final gid = _asInt(g['id']);
        final gName = _stripHtml((g['displayName'] ?? g['name'] ?? '').toString());
        final vals = (g['metaValues'] ?? g['metadataValues']) as List? ?? const [];
        if (gid <= 0 || gName.isEmpty || vals.isEmpty) continue;
        final options = <XimalayaMetaOption>[];
        final seenOpt = <int>{};
        for (final v in vals.whereType<Map<String, dynamic>>()) {
          final vid = _asInt(v['id']);
          final vName = _stripHtml(
            (v['displayName'] ?? v['name'] ?? '').toString(),
          );
          if (vid <= 0 || vName.isEmpty || !seenOpt.add(vid)) continue;
          options.add(
            XimalayaMetaOption(
              groupId: gid,
              groupName: gName,
              id: vid,
              displayName: vName,
            ),
          );
        }
        if (options.isNotEmpty) {
          parsedGroups.add(
            XimalayaFilterGroup(id: gid, name: gName, options: options),
          );
        }
      }

      // Order filter groups so book-finding essentials (完本/付费/播讲形式/会员畅听/题材细分) come first.
      int priorityOf(XimalayaFilterGroup g) => switch (g.id) {
        131 => 0, // 是否完本
        132 => 1, // 是否付费
        272 => 2, // 播讲形式
        249 => 3, // 会员畅听
        6 => 80, // 人群
        3 => 85, // 主播
        _ => 10, // Subcategory-specific genre / 风格 / 年代 / 类别
      };
      parsedGroups.sort((a, b) => priorityOf(a).compareTo(priorityOf(b)));

      final rawHot = data['hotWord'] as List? ?? const [];
      final hotWords = <String>[
        for (final h in rawHot)
          if (h != null && _stripHtml(h.toString()).isNotEmpty)
            _stripHtml(h.toString()),
      ];

      final meta = XimalayaCategoryMetadata(
        categoryId: catId,
        pinyin: pinyin,
        displayName: displayName,
        subcategoryCode: sub,
        subcategories: subcategories,
        filterGroups: parsedGroups.take(5).toList(growable: false),
        hotWords: hotWords,
      );
      if (_categoryMetaCache.length > 64) {
        _categoryMetaCache.remove(_categoryMetaCache.keys.first);
      }
      _categoryMetaCache[cacheKey] = meta;
      return meta;
    } catch (_) {
      return null;
    }
  }

  /// Paginated multi-dimensional book-finder query backed by
  /// `/revision/category/queryCategoryPageAlbums`.
  Future<XimalayaCategoryPage> fetchFilteredCategoryPage({
    required String category,
    String subcategoryCode = '',
    Map<int, int> metaSelections = const {},
    int sort = 1,
    int page = 1,
    int pageSize = 24,
  }) async {
    final safePage = max(1, page);
    final normalizedSort = sort.clamp(1, 3);

    if (category == '全部') {
      if (normalizedSort == 1) {
        final rec = await fetchRecommendedPlaylistsPage(
          limit: pageSize,
          page: safePage,
        );
        return XimalayaCategoryPage(
          albums: rec,
          total: rec.length < pageSize ? safePage * pageSize : 72,
          page: safePage,
          pageSize: pageSize,
        );
      }
      if (safePage > 1) {
        return XimalayaCategoryPage(
          albums: const [],
          total: pageSize,
          page: safePage,
          pageSize: pageSize,
        );
      }
      final cluster = normalizedSort == 2 ? 'new' : 'hotplay';
      final ranked = await fetchRankCluster(cluster, limit: pageSize);
      return XimalayaCategoryPage(
        albums: ranked,
        total: ranked.length,
        page: 1,
        pageSize: pageSize,
      );
    }

    final (pinyin, sub) = _resolveCategoryRoute(
      category,
      subcategoryCode: subcategoryCode,
    );

    if (pinyin != null) {
      final apiSort = switch (normalizedSort) {
        2 => 1, // 最近更新
        3 => 2, // 最多播放
        _ => 0, // 综合排序
      };
      final metaExpr = [
        for (final entry in metaSelections.entries)
          if (entry.key > 0 && entry.value > 0) '${entry.key}_${entry.value}',
      ].join('-');
      try {
        final uri = Uri.https(
          'www.ximalaya.com',
          '/revision/category/queryCategoryPageAlbums',
          {
            'category': pinyin,
            'subcategory': sub,
            'meta': metaExpr,
            'sort': '$apiSort',
            'page': '$safePage',
            'perPage': '$pageSize',
          },
        );
        final json = await _getWebJson(uri.toString());
        if (_asInt(json['ret']) == 200 && json['data'] is Map<String, dynamic>) {
          final data = json['data'] as Map<String, dynamic>;
          final rawAlbums = data['albums'] as List? ?? const [];
          final albums = rawAlbums
              .whereType<Map<String, dynamic>>()
              .map(_summaryFromExploreRow)
              .where((a) => a.id > 0)
              .toList();
          return XimalayaCategoryPage(
            albums: albums,
            total: _asInt(data['total'], fallback: albums.length),
            page: safePage,
            pageSize: pageSize,
          );
        }
      } catch (_) {}
    }

    // Fallback to sorted category / searchwsa for virtual categories like 播客
    final freeOnly = metaSelections[132] == 2722;
    final finishedOnly = metaSelections[131] == 2560;
    if (freeOnly || finishedOnly || pinyin == null) {
      try {
        final condition = switch (normalizedSort) {
          2 => 'recent',
          3 => 'play',
          _ => 'relation',
        };
        final bundle = await searchAdvanced(
          category,
          limit: pageSize,
          offset: (safePage - 1) * pageSize,
          filter: XimalayaSearchFilter(
            condition: condition,
            freeOnly: freeOnly,
            finishedOnly: finishedOnly,
            categoryId: _categoryIds[category],
          ),
        );
        return XimalayaCategoryPage(
          albums: bundle.playlists,
          total: bundle.playlists.length < pageSize
              ? (safePage - 1) * pageSize + bundle.playlists.length
              : safePage * pageSize + pageSize,
          page: safePage,
          pageSize: pageSize,
        );
      } catch (_) {}
    }

    final fallback = await fetchSortedCategoryPlaylists(
      category: category,
      limit: pageSize,
      offset: (safePage - 1) * pageSize,
      sort: normalizedSort,
    );
    return XimalayaCategoryPage(
      albums: fallback,
      total: fallback.length < pageSize
          ? (safePage - 1) * pageSize + fallback.length
          : safePage * pageSize + pageSize,
      page: safePage,
      pageSize: pageSize,
    );
  }

  @override
  Future<List<PlaylistSummary>> fetchCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
  }) => fetchSortedCategoryPlaylists(
    category: category,
    limit: limit,
    offset: offset,
    sort: 1,
  );

  @override
  Future<List<PlaylistSummary>> fetchSortedCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
    int sort = 1,
  }) async {
    final normalizedSort = sort.clamp(1, 3);
    if (category == '全部' && normalizedSort == 1 && offset == 0) {
      final rec = await fetchRecommendedPlaylists(limit: limit);
      if (rec.isNotEmpty) return rec;
    }

    if (category == '全部' && normalizedSort != 1) {
      final cluster = normalizedSort == 2 ? 'new' : 'hotplay';
      final ranked = await fetchRankCluster(cluster, limit: limit);
      if (ranked.isNotEmpty) return ranked;
    }

    final page = (offset ~/ max(1, limit)) + 1;
    final catId = category == '悬疑' ? 3 : _categoryIds[category];
    final metaQuery = category == '悬疑' ? '&metadataValues=%E6%82%AC%E7%96%91' : '';
    if (catId != null) {
      try {
        final json = await _getWebJson(
          'https://www.ximalaya.com/revision/category/v2/albums?pageNum=$page&pageSize=$limit&sort=$normalizedSort&categoryId=$catId$metaQuery',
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
      final condition = switch (normalizedSort) {
        2 => 'recent',
        3 => 'play',
        _ => 'relation',
      };
      final bundle = await _searchWsa(
        category == '全部' ? '热门有声书' : category,
        rows: limit,
        page: page,
        condition: condition,
      );
      if (bundle.playlists.isNotEmpty) return bundle.playlists;
    } catch (_) {}
    return const [];
  }

  @override
  Future<SearchSuggestBundle> fetchSearchSuggestions(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const SearchSuggestBundle();
    try {
      final encoded = Uri.encodeQueryComponent(trimmed);
      final json = await _getWebJson(
        'https://search.ximalaya.com/suggest?kw=$encoded&paidFilter=false&scope=all',
        signed: false,
      );
      final rawAlbums = json['albumResultList'] as List? ?? const [];
      final rawQueries = json['queryResultList'] as List? ?? const [];

      final albums = <PlaylistSummary>[];
      for (final row in rawAlbums.whereType<Map<String, dynamic>>()) {
        final id = _asInt(row['id']);
        final name = _stripHtml((row['keyword'] ?? '').toString());
        if (id <= 0 || name.isEmpty) continue;
        albums.add(
          PlaylistSummary(
            id: id,
            name: name,
            coverUrl: normalizeXimalayaImage(row['imgPath']),
            categoryTitle: _stripHtml((row['category'] ?? '').toString()),
            updateFrequency: _stripHtml((row['category'] ?? '').toString()),
            isAlbum: true,
            platform: MusicPlatformId.ximalaya,
          ),
        );
      }

      final seenWords = <String>{};
      final keywords = <String>[];
      for (final row in rawQueries.whereType<Map<String, dynamic>>()) {
        final w = _stripHtml((row['keyword'] ?? '').toString());
        if (w.isNotEmpty && seenWords.add(w)) {
          keywords.add(w);
        }
      }

      return SearchSuggestBundle(albums: albums, keywords: keywords);
    } catch (_) {
      return const SearchSuggestBundle();
    }
  }

  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) => searchAdvanced(keyword, limit: limit, offset: offset);

  /// Multi-filter book & episode search supporting sort condition
  /// (`relation` / `play` / `recent`), free-only, finished-only, and pagination.
  Future<SearchResultBundle> searchAdvanced(
    String keyword, {
    int limit = 30,
    int offset = 0,
    XimalayaSearchFilter filter = const XimalayaSearchFilter(),
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const SearchResultBundle();
    final page = (offset ~/ max(1, limit)) + 1;

    try {
      final wsa = await _searchWsa(
        trimmed,
        rows: limit,
        page: page,
        condition: filter.condition,
        paidFilter: filter.freeOnly,
        finishedOnly: filter.finishedOnly,
        categoryId: filter.categoryId,
      );
      if (wsa.playlists.isNotEmpty ||
          wsa.tracks.isNotEmpty ||
          wsa.anchors.isNotEmpty ||
          !filter.isDefault) {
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
        _getWebJson(
          'https://www.ximalaya.com/revision/search?core=user&kw=$encoded&page=$page&rows=16',
        ).catchError((_) => const <String, dynamic>{}),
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
      final userDocs =
          (((results[2]['data'] as Map?)?['result'] as Map?)?['response']
                  as Map?)?['docs']
              as List? ??
          const [];

      var playlists = albumDocs
          .whereType<Map<String, dynamic>>()
          .map(_summaryFromSearchAlbumDoc)
          .where((a) => a.id > 0)
          .toList();
      if (filter.freeOnly) {
        playlists = playlists.where((a) => !a.isPaid && !a.isVip).toList();
      }
      if (filter.finishedOnly) {
        playlists = playlists.where((a) => a.isFinished == true).toList();
      }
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
      var tracks = trackDocs
          .whereType<Map<String, dynamic>>()
          .map(_trackFromSearchDoc)
          .where((t) => t.id > 0)
          .toList();
      if (filter.freeOnly) {
        tracks = tracks.where((t) => !t.isPaid || t.isFree).toList();
      }
      final anchors = userDocs
          .whereType<Map<String, dynamic>>()
          .map(_anchorFromSearchDoc)
          .where((u) => u.uid > 0)
          .toList();

      return SearchResultBundle(
        tracks: tracks,
        playlists: playlists,
        albums: albums,
        anchors: anchors,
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

  /// "以书找书" — discovers similar audiobooks / shows using tags, category, or title.
  @override
  Future<List<PlaylistSummary>> fetchSimilarAlbums(
    int albumId, {
    required String title,
    List<String> tags = const [],
    String? categoryTitle,
    int limit = 10,
  }) async {
    const ignoredTags = {
      '付费',
      '免费',
      'VIP',
      '完结',
      '已完本',
      '连载中',
      '连载',
      '单人播',
      '双人播',
      '多人播',
      '有声书',
    };
    final meaningfulTags = [
      for (final t in tags)
        if (t.trim().length >= 2 && !ignoredTags.contains(t.trim())) t.trim(),
    ];
    final cleanTitle = title
        .split(RegExp(r'[|｜丨（(【\[\s]+'))
        .first
        .trim();
    final query = meaningfulTags.isNotEmpty
        ? meaningfulTags.take(2).join(' ')
        : (categoryTitle != null && categoryTitle.trim().isNotEmpty
              ? categoryTitle.trim()
              : cleanTitle);
    if (query.isEmpty) return const [];

    try {
      final bundle = await _searchWsa(
        query,
        rows: limit + 6,
        condition: 'play',
      );
      final seen = <int>{albumId};
      final out = <PlaylistSummary>[];
      for (final a in bundle.playlists) {
        if (a.id > 0 && seen.add(a.id)) {
          out.add(a);
          if (out.length >= limit) break;
        }
      }
      if (out.isNotEmpty) return out;
    } catch (_) {}

    if (categoryTitle != null && _categoryPinyins.containsKey(categoryTitle)) {
      final page = await fetchFilteredCategoryPage(
        category: categoryTitle,
        sort: 3,
        pageSize: limit + 4,
      );
      return page.albums.where((a) => a.id != albumId).take(limit).toList();
    }
    return const [];
  }

  Future<SearchResultBundle> _searchWsa(
    String keyword, {
    int rows = 30,
    int page = 1,
    String condition = 'relation',
    bool paidFilter = false,
    bool finishedOnly = false,
    int? categoryId,
  }) async {
    final uri = Uri.https('searchwsa.ximalaya.com', '/front/v1', {
      'appid': '0',
      'condition': condition,
      'core': 'all',
      'device': 'iPhone',
      'kw': keyword,
      'live': 'false',
      'needSemantic': 'true',
      'paidFilter': paidFilter ? 'true' : 'false',
      if (finishedOnly) 'is_finished': '2',
      if (categoryId != null && categoryId > 0) 'category_id': '$categoryId',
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
        (json['album'] as Map<String, dynamic>?)?['docs'] as List? ??
        (json['response'] as Map<String, dynamic>?)?['docs'] as List? ??
        const [];
    final trackDocs =
        (json['track'] as Map<String, dynamic>?)?['docs'] as List? ?? const [];
    final userDocs =
        (json['user'] as Map<String, dynamic>?)?['docs'] as List? ?? const [];

    var playlists = albumDocs
        .whereType<Map<String, dynamic>>()
        .map(_summaryFromSearchAlbumDoc)
        .where((a) => a.id > 0)
        .toList();
    if (paidFilter) {
      playlists = playlists.where((a) => !a.isPaid && !a.isVip).toList();
    }
    if (finishedOnly) {
      playlists = playlists.where((a) => a.isFinished == true).toList();
    }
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
    var tracks = trackDocs
        .whereType<Map<String, dynamic>>()
        .map(_trackFromSearchDoc)
        .where((t) => t.id > 0)
        .toList();
    if (paidFilter) {
      tracks = tracks.where((t) => !t.isPaid || t.isFree).toList();
    }
    final anchors = userDocs
        .whereType<Map<String, dynamic>>()
        .map(_anchorFromSearchDoc)
        .where((u) => u.uid > 0)
        .toList();

    return SearchResultBundle(
      tracks: tracks,
      playlists: playlists,
      albums: albums,
      anchors: anchors,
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

    final title = _stripHtml(
      (mainInfo['albumTitle'] ?? '喜马拉雅专辑').toString(),
    );
    final cover = normalizeXimalayaImage(mainInfo['cover']);
    final anchorName = _stripHtml(
      (anchorInfo['anchorName'] ?? '喜马拉雅主播').toString(),
    );
    final anchorId = _asInt(anchorInfo['anchorId']);
    final rawRichDesc =
        (mainInfo['detailRichIntro'] ??
                mainInfo['richIntro'] ??
                mainInfo['shortIntro'] ??
                '')
            .toString();
    final cleanDesc = _cleanRichText(rawRichDesc);
    final rawOutline = _cleanRichText((mainInfo['outline'] ?? '').toString());
    final sellingPoint = _stripHtml(
      (mainInfo['sellingPoint'] ??
              mainInfo['customTitle'] ??
              mainInfo['recommendReason'] ??
              mainInfo['bigshotRecommend'] ??
              '')
          .toString(),
    );
    final produceTeam = _stripHtml((mainInfo['produceTeam'] ?? '').toString());
    final updateDate = (mainInfo['updateDate'] ?? '').toString().trim();
    final playCount = _asInt(mainInfo['playCount']);
    final subscribeCount = _asInt(mainInfo['subscribeCount']);
    final isFinished = _parseFinished(mainInfo['isFinished']);
    final isSubscribed = mainInfo['isSubscribe'] == true;
    final albumIsVip =
        _asInt(mainInfo['vipType']) > 0 ||
        _asInt(mainInfo['ximiVipFreeType']) > 0;
    final albumIsPaid = mainInfo['isPaid'] == true;

    final tags = _extractAlbumTags(mainInfo);
    final anchor = anchorId > 0
        ? AnchorSummary(
            uid: anchorId,
            nickname: anchorName,
            avatarUrl: normalizeXimalayaImage(anchorInfo['anchorCover']),
            description: _cleanRichText(
              (anchorInfo['personalIntroduction'] ?? '').toString(),
            ),
            followersCount: _asInt(anchorInfo['anchorFansCount']),
            tracksCount: _asInt(anchorInfo['anchorTracksCount']),
            albumsCount: _asInt(anchorInfo['anchorAlbumsCount']),
            anchorGrade: _asInt(anchorInfo['anchorGrade']),
            isVerified:
                _asInt(anchorInfo['logoType']) > 0 ||
                _asInt(anchorInfo['anchorGrade']) >= 10,
          )
        : null;
    final relatedAlbums = <PlaylistSummary>[
      if (anchorInfo['anchorAlbumList'] is List)
        for (final row
            in (anchorInfo['anchorAlbumList'] as List)
                .whereType<Map<String, dynamic>>())
          if (_asInt(row['albumId'] ?? row['id']) > 0 &&
              _asInt(row['albumId'] ?? row['id']) != albumId)
            _summaryFromExploreRow({
              ...row,
              'anchorName': row['anchorName'] ?? anchorName,
            }),
    ];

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
      if (playCount >= 1000) '${formatCompactCount(playCount)}播放',
      if (isFinished != null) isFinished ? '已完结' : '连载中',
    ];

    return CollectionDetailData(
      id: albumId,
      title: title,
      subtitle: subParts.isEmpty ? '喜马拉雅专辑' : subParts.join(' · '),
      coverUrl: cover ?? tracks.firstOrNull?.coverUrl,
      description: cleanDesc,
      outline: rawOutline.isNotEmpty && rawOutline != cleanDesc
          ? rawOutline
          : null,
      sellingPoint: sellingPoint.isNotEmpty ? sellingPoint : null,
      produceTeam: produceTeam.isNotEmpty ? produceTeam : null,
      updateDate: updateDate.isNotEmpty ? updateDate : null,
      isFinished: isFinished,
      playCount: playCount,
      subscribeCount: subscribeCount,
      tags: tags,
      anchor: anchor,
      relatedAlbums: relatedAlbums,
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

  @override
  Future<AnchorDetailData?> fetchAnchorDetail(int anchorUid) async {
    if (anchorUid <= 0) return null;
    final referer = 'https://www.ximalaya.com/zhubo/$anchorUid';
    final responses = await Future.wait([
      _getWebJson(
        'https://www.ximalaya.com/revision/user/basic?uid=$anchorUid',
        referer: referer,
      ).catchError((_) => const <String, dynamic>{}),
      _getWebJson(
        'https://www.ximalaya.com/revision/user/pub?page=1&pageSize=30&keyWord=&uid=$anchorUid&orderType=2',
        referer: referer,
      ).catchError((_) => const <String, dynamic>{}),
      _getWebJson(
        'https://www.ximalaya.com/revision/user/track?page=1&pageSize=30&keyWord=&uid=$anchorUid&isAsc=false',
        referer: referer,
      ).catchError((_) => const <String, dynamic>{}),
    ]);

    final basicData =
        responses[0]['data'] as Map<String, dynamic>? ?? const {};
    final pubData = responses[1]['data'] as Map<String, dynamic>? ?? const {};
    final trackData = responses[2]['data'] as Map<String, dynamic>? ?? const {};

    final rawAlbums = pubData['albumList'] as List? ?? const [];
    final rawTracks = trackData['trackList'] as List? ?? const [];

    final nick = _stripHtml(
      (basicData['nickName'] ??
              basicData['nickname'] ??
              (rawAlbums.firstOrNull as Map?)?['anchorNickName'] ??
              (rawTracks.firstOrNull as Map?)?['nickname'] ??
              '喜马拉雅主播')
          .toString(),
    );

    final sig = _cleanRichText(
      (basicData['personalSignature'] ?? '').toString(),
    );
    final desc = _cleanRichText(
      (basicData['personalDescription'] ?? '').toString(),
    );
    final fullBio = [
      if (sig.isNotEmpty) sig,
      if (desc.isNotEmpty && desc != sig) desc,
    ].join('\n');

    final profile = AnchorSummary(
      uid: anchorUid,
      nickname: nick,
      avatarUrl: normalizeXimalayaImage(basicData['cover']),
      description: fullBio.isNotEmpty ? fullBio : null,
      followersCount: _asInt(basicData['fansCount']),
      tracksCount: max(
        _asInt(basicData['tracksCount']),
        _asInt(trackData['totalCount']),
      ),
      albumsCount: max(
        _asInt(basicData['albumsCount']),
        _asInt(pubData['totalCount']),
      ),
      anchorGrade: _asInt(basicData['anchorGrade']),
      isVerified:
          _asInt(basicData['logoType']) > 0 ||
          _asInt(basicData['anchorGrade']) >= 10,
    );

    final albums = <PlaylistSummary>[];
    for (final row in rawAlbums.whereType<Map<String, dynamic>>()) {
      final id = _asInt(row['id'] ?? row['albumId']);
      if (id <= 0) continue;
      albums.add(
        PlaylistSummary(
          id: id,
          name: _stripHtml((row['title'] ?? '有声专辑').toString()),
          coverUrl: normalizeXimalayaImage(row['coverPath'] ?? row['cover']),
          trackCount: _asInt(row['trackCount']),
          playCount: _asInt(row['playCount']),
          creatorName: _stripHtml(
            (row['anchorNickName'] ?? nick).toString(),
          ),
          anchorUid: anchorUid,
          description: _stripHtml(
            (row['subTitle'] ?? row['description'] ?? '').toString(),
          ),
          isFinished: _parseFinished(row['isFinished']),
          isPaid: row['isPaid'] == true,
          isVip: _asInt(row['vipType']) > 0,
          isAlbum: true,
          platform: MusicPlatformId.ximalaya,
        ),
      );
    }

    final tracks = <Track>[];
    for (final row in rawTracks.whereType<Map<String, dynamic>>()) {
      final id = _asInt(row['trackId'] ?? row['id']);
      if (id <= 0) continue;
      final durSec = _asInt(
        row['length'] ?? row['duration'],
        fallback: _parseClockSeconds(row['durationAsString']?.toString()),
      );
      final breakSec = _asNullableInt(row['breakSecond']);
      tracks.add(
        Track(
          id: id,
          name: _stripHtml((row['title'] ?? '有声节目').toString()),
          artists: [ArtistRef(id: anchorUid, name: nick)],
          album: AlbumRef(
            id: _asInt(row['albumId']),
            name: _stripHtml((row['albumTitle'] ?? nick).toString()),
            coverUrl: normalizeXimalayaImage(row['coverPath']),
            artistName: nick,
            platform: MusicPlatformId.ximalaya,
          ),
          durationMs: durSec * 1000,
          platform: MusicPlatformId.ximalaya,
          isPaid: row['isPaid'] == true,
          isFree: row['isPaid'] != true,
          playCount: _asInt(row['playCount']),
          publishedAt: row['createTimeAsString']?.toString(),
          breakSecond: (breakSec != null && breakSec > 0) ? breakSec : null,
        ),
      );
    }

    return AnchorDetailData(profile: profile, albums: albums, tracks: tracks);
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
    Map<String, dynamic>? json;
    try {
      json = await _getWebJson(
        'https://www.ximalaya.com/mobile-playpage/track/v3/baseInfo/$ts?device=web&trackId=${track.id}&trackQualityLevel=$qualityParam',
        referer: 'https://www.ximalaya.com/sound/${track.id}',
      );
    } catch (_) {
      if (hasCustomApi) {
        try {
          json = await _getCustomApi('/track/url', {
            'id': '${track.id}',
            'quality': preferredQuality.level,
          });
        } catch (_) {}
      }
    }

    final trackInfo = json?['trackInfo'] as Map<String, dynamic>? ?? json ?? const {};
    _rememberIntro(track.id, trackInfo['intro'] ?? trackInfo['richIntro']);

    bool isPaid = trackInfo['isPaid'] == true || track.isPaid;
    bool isFree = trackInfo.containsKey('isFree')
        ? trackInfo['isFree'] == true
        : track.isFree;
    bool isAuthorized = trackInfo['isAuthorized'] == true;
    bool isVipFree =
        trackInfo['isVipFree'] == true ||
        _asInt(trackInfo['vipFirstStatus']) > 0 ||
        track.isVipFree;
    int durationSec = _asInt(
      trackInfo['duration'],
      fallback: track.durationMs ~/ 1000,
    );
    int sampleSec = _asInt(trackInfo['sampleDuration']);

    final candidates = <_DecodedXmStream>[];
    _collectEncryptedPlayUrls(trackInfo['playUrlList'], candidates);
    _collectInlineMpayUrl(trackInfo, candidates);

    // Stage 2: Dedicated mpay endpoint (unlocks logged-in VIP / purchased episodes
    // and episodes whose streams are served exclusively via seed+RC4 mpay tokens)
    if (candidates.isEmpty) {
      try {
        final mpayJson = await _getWebJson(
          'https://mpay.ximalaya.com/mobile/track/pay/${track.id}/ts-$ts?device=pc&isBackend=true&_=$ts',
          referer: 'https://www.ximalaya.com/sound/${track.id}',
        );
        if (mpayJson['isAuthorized'] == true) isAuthorized = true;
        final mpaySample = _asInt(mpayJson['sampleDuration']);
        if (mpaySample > 0) sampleSec = mpaySample;
        final mpayDur = _asInt(mpayJson['duration']);
        if (mpayDur > 0) durationSec = mpayDur;
        _collectInlineMpayUrl(mpayJson, candidates);
        _collectEncryptedPlayUrls(mpayJson['playUrlList'], candidates);
      } catch (_) {}
    }

    // Stage 3: Mobile CA playpage fallback (sanitizes ESI tags & extracts direct CDN URLs)
    if (candidates.isEmpty && (!isPaid || isFree || isAuthorized)) {
      try {
        final caResp = await _http
            .get(
              Uri.parse(
                'https://mobile.ximalaya.com/mobile/v1/track/ca/playpage/${track.id}?device=iPhone',
              ),
              headers: {'User-Agent': _mobileAppUserAgent},
            )
            .timeout(const Duration(seconds: 8));
        if (caResp.statusCode == 200) {
          final sanitized = utf8
              .decode(caResp.bodyBytes, allowMalformed: true)
              .replaceAll(RegExp(r'<esi:include[^>]*/>'), 'null');
          final caJson = _parseJson(utf8.encode(sanitized));
          final caTrack =
              caJson['trackInfo'] as Map<String, dynamic>? ?? const {};
          _rememberIntro(
            track.id,
            caTrack['shortRichIntro'] ?? caTrack['intro'],
          );
          _collectCaDirectUrls(caTrack, candidates);
        }
      } catch (_) {}
    }

    // Stage 4: Custom fallback API if configured
    if (candidates.isEmpty && hasCustomApi) {
      try {
        final custom = await _getCustomApi('/track/url', {
          'id': '${track.id}',
          'quality': preferredQuality.level,
        });
        final direct = (custom['url'] ?? (custom['data'] as Map?)?['url'])
            ?.toString();
        if (direct != null && direct.startsWith('http')) {
          candidates.add(
            _DecodedXmStream(
              url: direct.startsWith('http://')
                  ? 'https://${direct.substring(7)}'
                  : direct,
              quality: preferredQuality,
              bitrate: 128000,
              format: direct.contains('.mp3') ? 'mp3' : 'm4a',
              sizeBytes: 0,
              badge: '直连音源',
            ),
          );
        }
      } catch (_) {}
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

    final headSkip = _asInt(trackInfo['headSkip']);
    final tailSkip = _asInt(trackInfo['tailSkip']);

    return SongStreamInfo(
      url: chosen.url,
      quality: chosen.quality,
      bitrate: chosen.bitrate,
      format: chosen.format,
      sizeBytes: chosen.sizeBytes,
      isTrial: isTrial,
      customBadge: isTrial ? '${chosen.badge} · 试听' : chosen.badge,
      headSkipSec: headSkip > 0 ? headSkip : null,
      tailSkipSec: tailSkip > 0 ? tailSkip : null,
    );
  }

  static void _collectEncryptedPlayUrls(
    Object? rawList,
    List<_DecodedXmStream> out,
  ) {
    if (rawList is! List) return;
    for (final item in rawList.whereType<Map<String, dynamic>>()) {
      final type = (item['type'] ?? '').toString().toUpperCase();
      final rawUrl = item['url']?.toString();
      final decrypted = (rawUrl != null && rawUrl.startsWith('https://'))
          ? rawUrl
          : XimalayaCrypto.decryptPlayUrl(rawUrl);
      if (decrypted == null || decrypted.isEmpty) continue;
      out.add(
        _DecodedXmStream.fromType(
          url: decrypted,
          type: type,
          sizeBytes: _asInt(item['fileSize']),
          explicitBitrate: _asInt(item['bitrate']),
        ),
      );
    }
  }

  static void _collectInlineMpayUrl(
    Map<String, dynamic> payload,
    List<_DecodedXmStream> out,
  ) {
    if (payload['fileId'] == null ||
        payload['seed'] == null ||
        payload['ep'] == null) {
      return;
    }
    final mpayUrl = XimalayaCrypto.buildMpayStreamUrl(
      domain: (payload['domain'] ?? 'https://audiopay.cos.tx.xmcdn.com')
          .toString(),
      fileId: payload['fileId'].toString(),
      seed: _asInt(payload['seed']),
      ep: payload['ep'].toString(),
      apiVersion: (payload['apiVersion'] ?? '1.0.0').toString(),
    );
    if (mpayUrl == null || mpayUrl.isEmpty) return;
    final dur = max(1, _asInt(payload['duration']));
    final bytes = _asInt(payload['totalLength']);
    final estKbps = bytes > 0 ? ((bytes * 8) ~/ (dur * 1000)) : 64;
    final high = estKbps >= 96;
    out.add(
      _DecodedXmStream(
        url: mpayUrl,
        quality: high ? AudioQualityLevel.exhigh : AudioQualityLevel.higher,
        bitrate: high ? 128000 : 64000,
        format: mpayUrl.contains('.mp3') ? 'mp3' : 'm4a',
        sizeBytes: bytes,
        badge: high ? '高清 128k' : '较高 64k',
      ),
    );
  }

  static void _collectCaDirectUrls(
    Map<String, dynamic> caTrack,
    List<_DecodedXmStream> out,
  ) {
    void addIfValid(
      Object? raw, {
      required AudioQualityLevel quality,
      required int bitrate,
      required String format,
      required String badge,
      int sizeBytes = 0,
    }) {
      if (raw == null) return;
      var u = raw.toString().trim();
      if (u.isEmpty) return;
      if (u.startsWith('http://')) {
        u = 'https://${u.substring(7)}';
      } else if (u.startsWith('//')) {
        u = 'https:$u';
      }
      if (!u.startsWith('https://')) return;
      out.add(
        _DecodedXmStream(
          url: u,
          quality: quality,
          bitrate: bitrate,
          format: format,
          sizeBytes: sizeBytes,
          badge: badge,
        ),
      );
    }

    addIfValid(
      caTrack['playPathHq'],
      quality: AudioQualityLevel.exhigh,
      bitrate: 128000,
      format: 'm4a',
      badge: '高清 128k',
      sizeBytes: _asInt(caTrack['playHqSize']),
    );
    addIfValid(
      caTrack['playPathAacv164'],
      quality: AudioQualityLevel.higher,
      bitrate: 64000,
      format: 'm4a',
      badge: '较高 64k',
      sizeBytes: _asInt(caTrack['playPathAacv164Size']),
    );
    addIfValid(
      caTrack['playUrl64'],
      quality: AudioQualityLevel.higher,
      bitrate: 64000,
      format: 'mp3',
      badge: '较高 64k',
      sizeBytes: _asInt(caTrack['playUrl64Size']),
    );
    addIfValid(
      caTrack['playUrl32'],
      quality: AudioQualityLevel.standard,
      bitrate: 32000,
      format: 'mp3',
      badge: '标准 32k',
      sizeBytes: _asInt(caTrack['playUrl32Size']),
    );
    addIfValid(
      caTrack['playPathAacv224'],
      quality: AudioQualityLevel.standard,
      bitrate: 24000,
      format: 'm4a',
      badge: '标准 32k',
      sizeBytes: _asInt(caTrack['playPathAacv224Size']),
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
    final richCached = _episodeRichIntroCache[track.id];
    if (richCached != null && richCached.trim().isNotEmpty) {
      return LyricsParser.parsePlainIntro(richCached);
    }

    // Primary: fetch full episode show notes (`richIntro`) + manuscript (`draft`)
    // from `/revision/track/simple` so podcast outlines, guest notes and timestamps
    // are never shadowed by the parent album summary.
    try {
      final simpleJson = await _getWebJson(
        'https://www.ximalaya.com/revision/track/simple?trackId=${track.id}',
        referer: 'https://www.ximalaya.com/sound/${track.id}',
      );
      final data = simpleJson['data'] as Map<String, dynamic>?;
      final info = data?['trackInfo'] as Map<String, dynamic>?;
      if (info != null) {
        final richIntro =
            (info['richIntro'] ?? info['shortIntro'] ?? '').toString().trim();
        final draft = (info['draft'] ?? '').toString().trim();
        final combined = [
          if (richIntro.isNotEmpty) richIntro,
          if (draft.isNotEmpty && draft != richIntro) '<p>── 节目文稿 ──</p>\n$draft',
        ].join('\n');
        if (combined.isNotEmpty) {
          _rememberIntro(track.id, combined, rich: true);
          final parsed = LyricsParser.parsePlainIntro(combined);
          if (!parsed.isEmpty) return parsed;
        }
      }
    } catch (_) {}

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

    return LyricsParser.parsePlainIntro(track.intro ?? track.albumIntro);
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
      creatorName: _stripHtml(
        (row['albumUserNickName'] ?? row['nickname'] ?? row['anchorName'] ?? '')
            .toString(),
      ),
      anchorUid: _asNullableInt(row['anchorUid'] ?? row['uid']),
      description: _stripHtml(
        (row['intro'] ?? row['customTitle'] ?? '').toString(),
      ),
      isFinished: _parseFinished(row['isFinished']),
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
      playCount: _asInt(row['playCount'] ?? row['play']),
      creatorName:
          (anchor?['anchorNickName'] ?? row['nickname'] ?? row['anchorName'])
              ?.toString(),
      anchorUid: _asNullableInt(anchor?['anchorUid'] ?? row['anchorUid']),
      description: _stripHtml((row['description'] ?? row['intro'] ?? '').toString()),
      isFinished: _parseFinished(row['isFinished']),
      isAlbum: true,
      isPaid: row['isPaid'] == true,
      isVip: _asInt(row['vipType']) > 0,
      platform: MusicPlatformId.ximalaya,
    );
  }

  PlaylistSummary _summaryFromSearchAlbumDoc(Map<String, dynamic> doc) {
    final rawScore = _asDouble(doc['score']);
    String? rankLabel;
    final rawRank = doc['albumRankList'];
    if (rawRank is Map<String, dynamic>) {
      final show = _stripHtml((rawRank['showLabel'] ?? '').toString());
      if (show.isNotEmpty) rankLabel = show;
    } else if (rawRank is List && rawRank.isNotEmpty && rawRank.first is Map) {
      final show = _stripHtml(
        ((rawRank.first as Map)['showLabel'] ?? '').toString(),
      );
      if (show.isNotEmpty) rankLabel = show;
    }
    return PlaylistSummary(
      id: _asInt(doc['id'] ?? doc['albumId']),
      name: _stripHtml((doc['title'] ?? doc['albumTitle'] ?? '未知专辑').toString()),
      coverUrl: normalizeXimalayaImage(
        doc['cover_path'] ?? doc['coverPath'] ?? doc['cover'],
      ),
      trackCount: _asInt(doc['tracks'] ?? doc['trackCount']),
      playCount: _asInt(doc['play'] ?? doc['playCount']),
      creatorName: _stripHtml(
        (doc['nickname'] ?? doc['anchorName'] ?? '').toString(),
      ),
      anchorUid: _asNullableInt(doc['uid'] ?? doc['anchorUid']),
      categoryTitle: _stripHtml((doc['category_title'] ?? '').toString()),
      rankLabel: rankLabel,
      isFinished: _parseFinished(doc['is_finished'] ?? doc['serialState']),
      score: rawScore > 0 ? rawScore : null,
      description: _stripHtml(
        (doc['recommend_reason'] ?? doc['custom_title'] ?? doc['intro'] ?? '')
            .toString(),
      ),
      isAlbum: true,
      isPaid: doc['is_paid'] == true || doc['isPaid'] == true,
      isVip:
          doc['isVipFree'] == true ||
          doc['is_vip'] == true ||
          _asInt(doc['vipFreeType']) > 0,
      platform: MusicPlatformId.ximalaya,
    );
  }

  AnchorSummary _anchorFromSearchDoc(Map<String, dynamic> doc) {
    final uid = _asInt(doc['uid'] ?? doc['id']);
    final desc = _stripHtml(
      (doc['personDescribe'] ??
              doc['pTtitle'] ??
              doc['personalSignature'] ??
              doc['intro'] ??
              '')
          .toString(),
    );
    return AnchorSummary(
      uid: uid,
      nickname: _stripHtml(
        (doc['nickname'] ?? doc['nickName'] ?? '喜马拉雅主播').toString(),
      ),
      avatarUrl: normalizeXimalayaImage(
        doc['smallPic'] ?? doc['logoPic'] ?? doc['avatar'] ?? doc['cover'],
      ),
      description: desc.isNotEmpty ? desc : null,
      followersCount: _asInt(doc['followers_counts'] ?? doc['fansCount']),
      tracksCount: _asInt(doc['tracks_counts'] ?? doc['tracksCount']),
      albumsCount: _asInt(doc['albums_counts'] ?? doc['albumsCount']),
      anchorGrade: _asInt(doc['anchorGrade']),
      isVerified:
          doc['isVerified'] == true ||
          _asInt(doc['verifyType']) > 0 ||
          _asInt(doc['vLogoType']) > 0,
    );
  }

  Track _trackFromSearchDoc(Map<String, dynamic> doc) {
    final id = _asInt(doc['id'] ?? doc['trackId']);
    final durationSec = _asDouble(doc['duration']);
    final albumId = _asInt(doc['album_id'] ?? doc['albumId']);
    final albumTitle = _stripHtml(
      (doc['album_title'] ?? doc['albumTitle'] ?? '喜马拉雅').toString(),
    );
    final nick = _stripHtml(
      (doc['nickname'] ?? doc['anchorName'] ?? '喜马拉雅主播').toString(),
    );
    final cover = normalizeXimalayaImage(
      doc['cover_path'] ??
          doc['album_cover_path'] ??
          doc['coverPath'] ??
          doc['coverSmall'],
    );
    final isPaid = doc['is_paid'] == true || doc['isPaid'] == true;
    final createdMs = _asInt(doc['created_at']);
    String? publishedAt;
    if (createdMs > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(createdMs);
      publishedAt =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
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
      playCount: _asInt(doc['count_play'] ?? doc['playCount']),
      likeCount: _asInt(doc['count_like']),
      commentCount: _asInt(doc['count_comment']),
      categoryTitle: _stripHtml((doc['category_title'] ?? '').toString()),
      publishedAt: publishedAt,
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
      albumIntro: albumIntro.isNotEmpty ? albumIntro : null,
      playCount: _asInt(row['playCount']),
      publishedAt: (row['createDateFormat'] ?? row['updateDate'] ?? '')
          .toString()
          .trim(),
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
    final rawReplies = row['replies'] as List?;
    final replies = rawReplies == null
        ? const <SongComment>[]
        : rawReplies
              .whereType<Map<String, dynamic>>()
              .map(_commentFromJson)
              .where((r) => r.content.isNotEmpty)
              .toList();
    return SongComment(
      id: _asInt(row['id']),
      content: _stripHtml((row['content'] ?? '').toString()),
      userName: _stripHtml((row['nickname'] ?? '喜马拉雅听友').toString()),
      avatarUrl: normalizeXimalayaImage(row['smallHeader']),
      likedCount: _asInt(row['likes']),
      timeText: timeText,
      replyCount: max(_asInt(row['replyCount']), replies.length),
      replies: replies,
    );
  }

  static List<String> _extractAlbumTags(Map<String, dynamic> mainInfo) {
    final seen = <String>{};
    final out = <String>[];
    void addTag(Object? raw) {
      if (raw == null) return;
      final s = _stripHtml(raw.toString());
      if (s.isNotEmpty && s.length <= 16 && seen.add(s)) {
        out.add(s);
      }
    }

    if (mainInfo['crumbs'] is Map<String, dynamic>) {
      final crumbs = mainInfo['crumbs'] as Map<String, dynamic>;
      addTag(crumbs['categoryTitle'] ?? crumbs['categoryName']);
      addTag(crumbs['subcategoryDisplayValue'] ?? crumbs['subcategoryName']);
    }
    if (mainInfo['metas'] is List) {
      for (final m in (mainInfo['metas'] as List).whereType<Map>()) {
        addTag(m['metaDisplayName'] ?? m['metaValue']);
      }
    }
    final rawTags = mainInfo['tags'];
    if (rawTags is List) {
      for (final t in rawTags) {
        if (t is Map) {
          addTag(t['tagName'] ?? t['name']);
        } else {
          addTag(t);
        }
      }
    } else if (rawTags is String && rawTags.isNotEmpty) {
      for (final part in rawTags.split(RegExp(r'[,，\s]+'))) {
        addTag(part);
      }
    }
    return out;
  }

  static bool? _parseFinished(Object? raw) {
    if (raw == null) return null;
    if (raw is bool) return raw;
    final code = _asInt(raw, fallback: -1);
    if (code == 2) return true;
    if (code == 1) return false;
    return null;
  }

  static int _parseClockSeconds(String? clock) {
    if (clock == null || clock.trim().isEmpty) return 0;
    final parts = clock.trim().split(':');
    if (parts.length == 3) {
      return (_asInt(parts[0]) * 3600) +
          (_asInt(parts[1]) * 60) +
          _asInt(parts[2]);
    }
    if (parts.length == 2) {
      return (_asInt(parts[0]) * 60) + _asInt(parts[1]);
    }
    return _asInt(clock);
  }

  static String _cleanRichText(String input) {
    if (input.isEmpty) return '';
    final lines = LyricsParser.parsePlainIntro(input).lines;
    return lines.map((l) => l.text).join('\n');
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
    if (type.contains('UHQ') ||
        type.contains('SHQ') ||
        type.contains('320') ||
        type.contains('256')) {
      final kbps = explicitBitrate > 0
          ? explicitBitrate
          : (type.contains('320') ? 320 : 256);
      return _DecodedXmStream(
        url: url,
        quality: AudioQualityLevel.lossless,
        bitrate: kbps * 1000,
        format: type.contains('MP3') ? 'mp3' : 'm4a',
        sizeBytes: sizeBytes,
        badge: '超清 ${kbps}k',
      );
    }
    if (type.contains('128') || type.contains('HQ')) {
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
