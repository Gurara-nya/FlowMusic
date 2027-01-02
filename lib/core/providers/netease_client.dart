import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;

import '../models/lyric_models.dart';
import '../models/music_models.dart';
import 'amll_lyrics_client.dart';
import 'music_provider.dart';
import 'netease_crypto.dart';

class QrLoginTicket {
  const QrLoginTicket({required this.unikey, required this.qrContentUrl});

  final String unikey;
  final String qrContentUrl;
}

class QrLoginPollResult {
  const QrLoginPollResult({
    required this.code,
    required this.message,
    this.cookieString,
  });

  /// 801 = waiting scan, 802 = scanned waiting confirm, 803 = authorized, 800 = expired
  final int code;
  final String message;
  final String? cookieString;

  bool get isSuccess => code == 803;
  bool get isExpired => code == 800;
}

/// Pure-Dart NetEase Cloud Music client supporting:
/// 1) Direct official encrypted API (`weapi` + `eapi`) — zero extra server needed!
/// 2) Optional custom `NeteaseCloudMusicApi` server fallback URL configured in Settings.
class NeteaseClient implements MusicProvider {
  NeteaseClient({
    http.Client? httpClient,
    String initialCookie = '',
    String customApiBaseUrl = '',
  }) : _http = httpClient ?? http.Client(),
       _cookieString = initialCookie,
       _customApiBaseUrl = _normalizeBaseUrl(customApiBaseUrl) {
    _amllClient = AmllLyricsClient(_http);
    _rebuildCookieMap(_cookieString);
  }

  final http.Client _http;
  late final AmllLyricsClient _amllClient;

  String _cookieString;
  String _customApiBaseUrl;
  final Map<String, String> _cookies = {};

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static final String _anonymousDeviceId = List<int>.generate(
    26,
    (i) => Random(42 + i).nextInt(16),
  ).map((e) => e.toRadixString(16).toUpperCase()).join();

  @override
  MusicPlatformId get platformId => MusicPlatformId.netease;

  String get cookieString => _cookieString;
  String get customApiBaseUrl => _customApiBaseUrl;
  bool get hasLoginCookie => (_cookies['MUSIC_U'] ?? '').isNotEmpty;
  bool get hasCustomApi => _customApiBaseUrl.isNotEmpty;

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

    // Support either "MUSIC_U=xxx; __csrf=yyy" or raw MUSIC_U token pasted directly
    if (!raw.contains('=')) {
      _cookies['MUSIC_U'] = raw.trim();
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

  String _buildCookieHeader({bool forEapi = false}) {
    final merged = <String, String>{
      'os': 'pc',
      'appver': '3.0.18.203152',
      'deviceId': _anonymousDeviceId,
      if (forEapi)
        'osver': 'Microsoft-Windows-11-Professional-build-26200-64bit',
      ..._cookies,
    };
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<Map<String, dynamic>> _postWeapi(
    String path,
    Map<String, dynamic> data,
  ) async {
    final payload = <String, dynamic>{
      ...data,
      'csrf_token': _cookies['__csrf'] ?? '',
    };
    // The discovery requests start inside the first build. Only the
    // serializable form goes to the worker. Keep credentials in the HTTP
    // header consistent with the payload if the active account changes.
    final cookie = _buildCookieHeader();
    final encrypted = await compute(
      NeteaseCrypto.weapi,
      payload,
      debugLabel: 'music.request',
    );
    final uri = Uri.parse('https://music.163.com$path');

    final resp = await _http
        .post(
          uri,
          headers: {
            'User-Agent': _desktopUserAgent,
            'Referer': 'https://music.163.com/',
            'Origin': 'https://music.163.com',
            'Content-Type': 'application/x-www-form-urlencoded',
            'Cookie': cookie,
          },
          body: encrypted,
        )
        .timeout(const Duration(seconds: 12));

    _absorbSetCookie(resp.headers['set-cookie']);
    return _decodeJson(resp.bodyBytes);
  }

  Future<Map<String, dynamic>> _postEapi(
    String apiPath,
    Map<String, dynamic> data,
  ) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final header = <String, dynamic>{
      'osver': 'Microsoft-Windows-11-Professional-build-26200-64bit',
      'deviceId': _anonymousDeviceId,
      'os': 'pc',
      'appver': '3.0.18.203152',
      'versioncode': '140',
      'mobilename': '',
      'buildver': (nowMs ~/ 1000).toString(),
      'resolution': '1920x1080',
      '__csrf': _cookies['__csrf'] ?? '',
      'channel': 'netease',
      'requestId': '${nowMs}_${Random().nextInt(9000) + 1000}',
      if (_cookies['MUSIC_U'] != null) 'MUSIC_U': _cookies['MUSIC_U'],
    };

    final payload = <String, dynamic>{...data, 'header': header, 'e_r': false};

    final encrypted = NeteaseCrypto.eapi(apiPath, payload);
    final eapiEndpoint = apiPath.replaceFirst('/api/', '/eapi/');
    final uri = Uri.parse('https://interface3.music.163.com$eapiEndpoint');

    final resp = await _http
        .post(
          uri,
          headers: {
            'User-Agent': _desktopUserAgent,
            'Referer': 'https://music.163.com/',
            'Content-Type': 'application/x-www-form-urlencoded',
            'Cookie': _buildCookieHeader(forEapi: true),
          },
          body: encrypted,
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
      throw StateError('No custom NeteaseCloudMusicApi configured');
    }
    final baseUri = Uri.parse('$_customApiBaseUrl$path');
    final mergedQuery = <String, String>{
      ...?query,
      if (_cookieString.isNotEmpty) 'cookie': _cookieString,
    };
    final uri = baseUri.replace(queryParameters: mergedQuery);
    final resp = await _http
        .get(uri, headers: {'User-Agent': 'FlowMusic/1.0'})
        .timeout(const Duration(seconds: 10));
    return _decodeJson(resp.bodyBytes);
  }

  void _absorbSetCookie(String? setCookieHeader) {
    if (setCookieHeader == null || setCookieHeader.isEmpty) return;
    final tokenMatches = RegExp(r'(MUSIC_U|__csrf|NMTID)=([^;,\s]+)')
        .allMatches(setCookieHeader);
    var changed = false;
    for (final m in tokenMatches) {
      final key = m.group(1)!;
      final val = m.group(2)!;
      if (val.isNotEmpty && _cookies[key] != val) {
        _cookies[key] = val;
        changed = true;
      }
    }
    if (changed) {
      _cookieString = _cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
    }
  }

  static Future<Map<String, dynamic>> _decodeJson(List<int> bytes) async {
    // Small replies such as playback flags can finish immediately. Keep
    // large discovery and collection replies out of the animation loop.
    if (bytes.length < 32 * 1024) return _parseJson(bytes);
    return compute(_parseJson, bytes, debugLabel: 'music.catalog');
  }

  static Map<String, dynamic> _parseJson(List<int> bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{'data': decoded};
  }

  // ---------------------------------------------------------------------------
  // Authentication & User Library
  // ---------------------------------------------------------------------------

  Future<QrLoginTicket> createQrLoginTicket() async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/login/qrcode/unikey', {'type': 1});
    } catch (_) {
      if (!hasCustomApi) rethrow;
      final custom = await _getCustomApi('/login/qr/key', {
        'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
      });
      json = (custom['data'] is Map<String, dynamic>)
          ? custom['data'] as Map<String, dynamic>
          : custom;
    }

    final unikey = (json['unikey'] ?? '').toString();
    if (unikey.isEmpty) {
      throw Exception('获取网易云登录二维码失败 (${json['code']})');
    }
    return QrLoginTicket(
      unikey: unikey,
      qrContentUrl: 'https://music.163.com/login?codekey=$unikey',
    );
  }

  Future<QrLoginPollResult> pollQrLoginStatus(String unikey) async {
    try {
      final payload = <String, dynamic>{
        'key': unikey,
        'type': 1,
        'csrf_token': _cookies['__csrf'] ?? '',
      };
      final encrypted = NeteaseCrypto.weapi(payload);
      final resp = await _http
          .post(
            Uri.parse('https://music.163.com/weapi/login/qrcode/client/login'),
            headers: {
              'User-Agent': _desktopUserAgent,
              'Referer': 'https://music.163.com/',
              'Content-Type': 'application/x-www-form-urlencoded',
              'Cookie': _buildCookieHeader(),
            },
            body: encrypted,
          )
          .timeout(const Duration(seconds: 10));

      _absorbSetCookie(resp.headers['set-cookie']);
      final json = await _decodeJson(resp.bodyBytes);
      final code = (json['code'] as num?)?.toInt() ?? 0;
      final msg = (json['message'] ?? '').toString();

      if (code == 803 && json['cookie'] is String) {
        _absorbSetCookie(json['cookie'] as String);
      }

      return QrLoginPollResult(
        code: code,
        message: msg,
        cookieString: code == 803 ? _cookieString : null,
      );
    } catch (_) {
      if (!hasCustomApi) rethrow;
      final json = await _getCustomApi('/login/qr/check', {
        'key': unikey,
        'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
      });
      final code = (json['code'] as num?)?.toInt() ?? 0;
      if (code == 803 && json['cookie'] is String) {
        updateCookie(json['cookie'] as String);
      }
      return QrLoginPollResult(
        code: code,
        message: (json['message'] ?? '').toString(),
        cookieString: code == 803 ? _cookieString : null,
      );
    }
  }

  Future<NeteaseAccountProfile?> fetchCurrentAccount() async {
    if (!hasLoginCookie) return null;
    try {
      final json = await _postWeapi('/weapi/nuser/account/get', {});
      final profile = json['profile'];
      if (profile is Map<String, dynamic>) {
        return NeteaseAccountProfile.fromJson(profile);
      }
    } catch (_) {
      // Fall through to custom API if configured
    }
    if (hasCustomApi) {
      try {
        final json = await _getCustomApi('/user/account');
        final profile = json['profile'];
        if (profile is Map<String, dynamic>) {
          return NeteaseAccountProfile.fromJson(profile);
        }
      } catch (_) {}
    }
    return null;
  }

  Future<List<PlaylistSummary>> fetchUserPlaylists(int uid) async {
    if (uid <= 0) return const [];
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/user/playlist', {
        'uid': uid,
        'limit': 100,
        'offset': 0,
        'includeVideo': true,
      });
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/user/playlist', {
        'uid': uid.toString(),
        'limit': '100',
      });
    }
    final list = json['playlist'] as List?;
    if (list == null) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistSummary.fromNeteaseJson)
        .toList();
  }

  /// Fetches the signed-in user's NetEase cloud recent played songs
  /// (`/weapi/play-record/song/list`, with `/weapi/v1/play/record` & custom API fallbacks).
  Future<List<NeteaseCloudHistoryEntry>> fetchCloudRecentSongs({
    int limit = 100,
    int? uid,
  }) async {
    if (!hasLoginCookie && !hasCustomApi) return const [];
    List<NeteaseCloudHistoryEntry> parseRecentList(Map<String, dynamic> json) {
      final data = json['data'];
      final rawList = data is Map<String, dynamic> ? data['list'] : null;
      if (rawList is! List) return const [];
      final entries = <NeteaseCloudHistoryEntry>[];
      final seen = <int>{};
      for (final item in rawList.whereType<Map<String, dynamic>>()) {
        final songData = item['data'];
        if (songData is! Map<String, dynamic>) continue;
        final track = Track.fromNeteaseJson(songData);
        if (track.id <= 0 || !seen.add(track.id)) continue;
        final playTime = (item['playTime'] as num?)?.toInt() ?? 0;
        entries.add(
          NeteaseCloudHistoryEntry(track: track, playedAtMs: playTime),
        );
      }
      return entries;
    }

    if (hasLoginCookie) {
      try {
        final json = await _postWeapi('/weapi/play-record/song/list', {
          'limit': limit,
        });
        final parsed = parseRecentList(json);
        if (parsed.isNotEmpty) return parsed;
      } catch (_) {}

      if (uid != null && uid > 0) {
        try {
          final json = await _postWeapi('/weapi/v1/play/record', {
            'uid': uid,
            'type': 1,
          });
          final rows = (json['weekData'] ?? json['allData']) as List?;
          if (rows != null) {
            final entries = <NeteaseCloudHistoryEntry>[];
            final seen = <int>{};
            for (final row in rows.whereType<Map<String, dynamic>>()) {
              final song = row['song'];
              if (song is! Map<String, dynamic>) continue;
              final track = Track.fromNeteaseJson(song);
              if (track.id <= 0 || !seen.add(track.id)) continue;
              entries.add(NeteaseCloudHistoryEntry(track: track, playedAtMs: 0));
              if (entries.length >= limit) break;
            }
            if (entries.isNotEmpty) return entries;
          }
        } catch (_) {}
      }
    }

    if (hasCustomApi) {
      try {
        final json = await _getCustomApi('/record/recent/song', {
          'limit': '$limit',
        });
        return parseRecentList(json);
      } catch (_) {}
    }
    return const [];
  }

  /// Fetches the signed-in user's recently played NetEase playlists and albums,
  /// ordered by most recent `playTime`.
  Future<List<PlaylistSummary>> fetchCloudRecentCollections({
    int limit = 18,
  }) async {
    if (!hasLoginCookie && !hasCustomApi) return const [];
    final scored = <(int, PlaylistSummary)>[];

    Future<void> loadPlaylists() async {
      Map<String, dynamic>? json;
      if (hasLoginCookie) {
        try {
          json = await _postWeapi('/weapi/play-record/playlist/list', {
            'limit': limit,
          });
        } catch (_) {}
      }
      if ((json == null || json['data'] == null) && hasCustomApi) {
        try {
          json = await _getCustomApi('/record/recent/playlist', {
            'limit': '$limit',
          });
        } catch (_) {}
      }
      final data = json?['data'];
      final list = data is Map<String, dynamic> ? data['list'] : null;
      if (list is! List) return;
      for (final item in list.whereType<Map<String, dynamic>>()) {
        final raw = item['data'];
        if (raw is! Map<String, dynamic>) continue;
        final summary = PlaylistSummary.fromNeteaseJson(raw);
        if (summary.id <= 0) continue;
        final ts = (item['playTime'] as num?)?.toInt() ?? 0;
        scored.add((ts, summary));
      }
    }

    Future<void> loadAlbums() async {
      Map<String, dynamic>? json;
      if (hasLoginCookie) {
        try {
          json = await _postWeapi('/weapi/play-record/album/list', {
            'limit': max(8, limit ~/ 2),
          });
        } catch (_) {}
      }
      if ((json == null || json['data'] == null) && hasCustomApi) {
        try {
          json = await _getCustomApi('/record/recent/album', {
            'limit': '${max(8, limit ~/ 2)}',
          });
        } catch (_) {}
      }
      final data = json?['data'];
      final list = data is Map<String, dynamic> ? data['list'] : null;
      if (list is! List) return;
      for (final item in list.whereType<Map<String, dynamic>>()) {
        final raw = item['data'];
        if (raw is! Map<String, dynamic>) continue;
        final album = AlbumRef.fromJson(raw);
        if (album.id <= 0) continue;
        final ts = (item['playTime'] as num?)?.toInt() ?? 0;
        scored.add((
          ts,
          PlaylistSummary(
            id: album.id,
            name: album.name,
            coverUrl: album.coverUrl,
            creatorName: album.artistName,
            trackCount: album.size ?? 0,
            isAlbum: true,
          ),
        ));
      }
    }

    await Future.wait([loadPlaylists(), loadAlbums()]);
    if (scored.isEmpty) return const [];
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    final seen = <String>{};
    final out = <PlaylistSummary>[];
    for (final (_, item) in scored) {
      if (seen.add('${item.isAlbum}:${item.id}')) {
        out.add(item);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  /// Fetches the user's cloud red-heart song IDs (`/weapi/song/like/get`).
  Future<List<int>> fetchLikedSongIds(int uid) async {
    if (uid <= 0 || (!hasLoginCookie && !hasCustomApi)) return const [];
    Map<String, dynamic>? json;
    if (hasLoginCookie) {
      try {
        json = await _postWeapi('/weapi/song/like/get', {'uid': uid});
      } catch (_) {}
    }
    if ((json == null || json['ids'] == null) && hasCustomApi) {
      try {
        json = await _getCustomApi('/likelist', {'uid': '$uid'});
      } catch (_) {}
    }
    final ids = json?['ids'];
    if (ids is! List) return const [];
    return ids
        .map((e) => (e as num?)?.toInt() ?? 0)
        .where((id) => id > 0)
        .toList(growable: false);
  }

  /// Hydrates the user's cloud red-heart songs into playable [Track] items.
  Future<List<Track>> fetchLikedTracks(int uid, {int limit = 120}) async {
    final ids = await fetchLikedSongIds(uid);
    if (ids.isEmpty) return const [];
    final capped = ids.take(limit).toList(growable: false);
    final details = await fetchSongDetails(capped);
    if (details.isEmpty) return const [];
    final byId = {for (final t in details) t.id: t};
    return [
      for (final id in capped) ?byId[id],
    ];
  }

  /// Two-way NetEase cloud red-heart sync (`/weapi/radio/like`).
  Future<bool> setTrackLike(int trackId, {required bool like}) async {
    if (trackId <= 0 || (!hasLoginCookie && !hasCustomApi)) return false;
    if (hasLoginCookie) {
      try {
        final json = await _postWeapi('/weapi/radio/like', {
          'alg': 'itembased',
          'trackId': '$trackId',
          'like': like,
          'time': '3',
        });
        if ((json['code'] as num?)?.toInt() == 200) return true;
      } catch (_) {}
    }
    if (hasCustomApi) {
      try {
        final json = await _getCustomApi('/like', {
          'id': '$trackId',
          'like': '$like',
        });
        if ((json['code'] as num?)?.toInt() == 200) return true;
      } catch (_) {}
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Discovery, Charts, Search & Collection Details
  // ---------------------------------------------------------------------------

  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylists({
    int limit = 18,
  }) async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/personalized/playlist', {
        'limit': limit,
        'total': true,
        'n': 1000,
      });
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/personalized', {'limit': '$limit'});
    }
    final list = json['result'] as List?;
    if (list == null) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistSummary.fromNeteaseJson)
        .toList();
  }

  @override
  Future<List<Track>> fetchRecommendedSongs({int limit = 24}) async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/personalized/newsong', {
        'type': 'recommend',
        'limit': limit,
        'areaId': 0,
      });
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/personalized/newsong', {'limit': '$limit'});
    }
    final list = json['result'] as List?;
    if (list == null) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(Track.fromNeteaseJson)
        .where((t) => t.id > 0)
        .toList();
  }

  @override
  Future<List<Track>> fetchDailyRecommendedSongs() async {
    if (!hasLoginCookie) {
      return fetchRecommendedSongs(limit: 20);
    }
    try {
      final json = await _postWeapi('/weapi/v3/discovery/recommend/songs', {});
      final data = json['data'];
      if (data is Map<String, dynamic> && data['dailySongs'] is List) {
        final tracks = (data['dailySongs'] as List)
            .whereType<Map<String, dynamic>>()
            .map(Track.fromNeteaseJson)
            .toList();
        if (tracks.isNotEmpty) return tracks;
      }
    } catch (_) {
      if (hasCustomApi) {
        try {
          final json = await _getCustomApi('/recommend/songs');
          final data = json['data'];
          if (data is Map<String, dynamic> && data['dailySongs'] is List) {
            return (data['dailySongs'] as List)
                .whereType<Map<String, dynamic>>()
                .map(Track.fromNeteaseJson)
                .toList();
          }
        } catch (_) {}
      }
    }
    return fetchRecommendedSongs(limit: 20);
  }

  @override
  Future<List<PlaylistSummary>> fetchToplists() async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/toplist', {});
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/toplist');
    }
    final list = json['list'] as List?;
    if (list == null) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map((e) => PlaylistSummary.fromNeteaseJson(e, isChart: true))
        .toList();
  }

  @override
  Future<List<String>> fetchHotSearchKeywords() async {
    try {
      final json = await _postWeapi('/weapi/search/hot', {'type': 1111});
      final result = json['result'];
      if (result is Map<String, dynamic> && result['hots'] is List) {
        final words = (result['hots'] as List)
            .whereType<Map<String, dynamic>>()
            .map((e) => (e['first'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (words.isNotEmpty) return words;
      }
    } catch (_) {
      if (hasCustomApi) {
        try {
          final json = await _getCustomApi('/search/hot');
          final result = json['result'];
          if (result is Map<String, dynamic> && result['hots'] is List) {
            return (result['hots'] as List)
                .whereType<Map<String, dynamic>>()
                .map((e) => (e['first'] ?? '').toString().trim())
                .where((s) => s.isNotEmpty)
                .toList();
          }
        } catch (_) {}
      }
    }
    return const [
      '周杰伦',
      '陈奕迅',
      '孙燕姿',
      '草东没有派对',
      '万能青年旅店',
      'RADWIMPS',
      '宇多田ヒカル',
      'Taylor Swift',
    ];
  }

  @override
  Future<List<PlaylistSummary>> fetchRecommendedPlaylistsPage({
    int limit = 18,
    int page = 1,
  }) => fetchRecommendedPlaylists(limit: limit);

  @override
  Future<List<PlaylistSummary>> fetchSimilarAlbums(
    int albumId, {
    required String title,
    List<String> tags = const [],
    String? categoryTitle,
    int limit = 10,
  }) async => const [];

  @override
  Future<List<PlaylistSummary>> fetchSortedCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
    int sort = 1,
  }) => fetchCategoryPlaylists(category: category, limit: limit, offset: offset);

  @override
  Future<SearchSuggestBundle> fetchSearchSuggestions(String keyword) async =>
      const SearchSuggestBundle();

  @override
  Future<AnchorDetailData?> fetchAnchorDetail(int anchorUid) async => null;

  @override
  Future<List<PlaylistSummary>> fetchCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
  }) async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/playlist/list', {
        'cat': category,
        'order': 'hot',
        'limit': limit,
        'offset': offset,
        'total': true,
      });
    } catch (_) {
      if (!hasCustomApi) return const [];
      json = await _getCustomApi('/top/playlist', {
        'cat': category,
        'limit': '$limit',
        'offset': '$offset',
      });
    }
    final list = json['playlists'] as List?;
    if (list == null) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistSummary.fromNeteaseJson)
        .toList();
  }

  @override
  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const SearchResultBundle();

    final results = await Future.wait([
      _searchByType(trimmed, type: 1, limit: limit, offset: offset),
      _searchByType(trimmed, type: 1000, limit: 16, offset: offset),
      _searchByType(trimmed, type: 10, limit: 16, offset: offset),
    ]);

    final songResult = results[0]['result'];
    final playlistResult = results[1]['result'];
    final albumResult = results[2]['result'];

    final tracks =
        (songResult is Map<String, dynamic> && songResult['songs'] is List)
        ? (songResult['songs'] as List)
              .whereType<Map<String, dynamic>>()
              .map(Track.fromNeteaseJson)
              .toList()
        : const <Track>[];

    final playlists =
        (playlistResult is Map<String, dynamic> &&
            playlistResult['playlists'] is List)
        ? (playlistResult['playlists'] as List)
              .whereType<Map<String, dynamic>>()
              .map(PlaylistSummary.fromNeteaseJson)
              .toList()
        : const <PlaylistSummary>[];

    final albums =
        (albumResult is Map<String, dynamic> && albumResult['albums'] is List)
        ? (albumResult['albums'] as List)
              .whereType<Map<String, dynamic>>()
              .map(AlbumRef.fromJson)
              .toList()
        : const <AlbumRef>[];

    return SearchResultBundle(
      tracks: tracks,
      playlists: playlists,
      albums: albums,
    );
  }

  Future<Map<String, dynamic>> _searchByType(
    String keyword, {
    required int type,
    required int limit,
    required int offset,
  }) async {
    try {
      final res = await _postEapi('/api/cloudsearch/pc', {
        's': keyword,
        'type': type,
        'limit': limit,
        'offset': offset,
        'total': true,
      });
      if (res['result'] != null) return res;
    } catch (_) {}

    try {
      final res = await _postWeapi('/weapi/cloudsearch/get/web', {
        's': keyword,
        'type': type,
        'limit': limit,
        'offset': offset,
        'total': true,
      });
      if (res['result'] != null) return res;
    } catch (_) {}

    if (hasCustomApi) {
      return _getCustomApi('/cloudsearch', {
        'keywords': keyword,
        'type': '$type',
        'limit': '$limit',
        'offset': '$offset',
      });
    }
    return const {};
  }

  @override
  Future<CollectionDetailData> fetchPlaylistDetail(int playlistId) async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/v6/playlist/detail', {
        'id': playlistId,
        'n': 100000,
        's': 8,
      });
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/playlist/detail', {'id': '$playlistId'});
    }

    final playlist = json['playlist'];
    if (playlist is! Map<String, dynamic>) {
      throw Exception('歌单加载失败 (${json['code'] ?? '无返回'})');
    }

    final initialTracks = (playlist['tracks'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Track.fromNeteaseJson)
        .toList();

    final trackIdObjs = (playlist['trackIds'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((e) => (e['id'] as num?)?.toInt() ?? 0)
        .where((id) => id > 0)
        .toList();

    List<Track> allTracks = initialTracks;
    // Hydrate up to 200 tracks if playlist returned truncated `tracks`
    if (trackIdObjs.length > initialTracks.length) {
      final cappedIds = trackIdObjs.take(200).toList();
      final existingMap = {for (final t in initialTracks) t.id: t};
      final missingIds = cappedIds
          .where((id) => !existingMap.containsKey(id))
          .toList();
      if (missingIds.isNotEmpty) {
        final fetched = await fetchSongDetails(missingIds);
        for (final t in fetched) {
          existingMap[t.id] = t;
        }
        allTracks = cappedIds
            .map((id) => existingMap[id])
            .whereType<Track>()
            .toList();
      }
    }

    final summary = PlaylistSummary.fromNeteaseJson(playlist);
    return CollectionDetailData(
      id: summary.id,
      title: summary.name,
      subtitle: summary.subtitle,
      coverUrl: summary.coverUrl ?? allTracks.firstOrNull?.coverUrl,
      description: summary.description,
      tracks: allTracks,
    );
  }

  Future<List<Track>> fetchSongDetails(List<int> ids) async {
    if (ids.isEmpty) return const [];
    try {
      final cParam = jsonEncode(ids.map((id) => {'id': id}).toList());
      final json = await _postWeapi('/weapi/v3/song/detail', {'c': cParam});
      final songs = json['songs'] as List?;
      if (songs != null) {
        return songs
            .whereType<Map<String, dynamic>>()
            .map(Track.fromNeteaseJson)
            .toList();
      }
    } catch (_) {
      if (hasCustomApi) {
        final json = await _getCustomApi('/song/detail', {
          'ids': ids.join(','),
        });
        final songs = json['songs'] as List?;
        if (songs != null) {
          return songs
              .whereType<Map<String, dynamic>>()
              .map(Track.fromNeteaseJson)
              .toList();
        }
      }
    }
    return const [];
  }

  @override
  Future<CollectionDetailData> fetchAlbumDetail(int albumId) async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/v1/album/$albumId', {});
    } catch (_) {
      if (!hasCustomApi) rethrow;
      json = await _getCustomApi('/album', {'id': '$albumId'});
    }

    final albumJson = json['album'] as Map<String, dynamic>? ?? const {};
    final album = AlbumRef.fromJson(albumJson);
    final songs = (json['songs'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((s) {
          final merged = <String, dynamic>{
            ...s,
            if (s['al'] == null) 'al': albumJson,
          };
          return Track.fromNeteaseJson(merged);
        })
        .toList();

    final desc = albumJson['description']?.toString().trim();
    final subParts = <String>[
      if (album.artistName != null && album.artistName!.isNotEmpty)
        album.artistName!,
      if (songs.isNotEmpty) '${songs.length} 首',
    ];

    return CollectionDetailData(
      id: album.id > 0 ? album.id : albumId,
      title: album.name,
      subtitle: subParts.isEmpty ? '专辑' : subParts.join(' · '),
      coverUrl: album.coverUrl ?? songs.firstOrNull?.coverUrl,
      description: desc,
      tracks: songs,
      isAlbum: true,
    );
  }

  @override
  Future<CollectionDetailData> fetchAlbumPage(
    int albumId, {
    int page = 1,
    int pageSize = 30,
    bool ascending = true,
  }) => fetchAlbumDetail(albumId);

  // ---------------------------------------------------------------------------
  // Stream Resolution, Multi-Source Lyrics & Comments
  // ---------------------------------------------------------------------------

  @override
  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  }) async {
    // Ordered quality fallback ladder from user's preference down to standard
    final all = AudioQualityLevel.values;
    final startIdx = all.indexOf(preferredQuality);
    final ladder = <AudioQualityLevel>[
      for (int i = startIdx; i >= 0; i--) all[i],
    ];

    for (final q in ladder) {
      final direct = await _tryResolveAtQuality(track.id, q);
      if (direct != null) return direct;
    }

    // Custom API fallback if configured
    if (hasCustomApi) {
      try {
        final json = await _getCustomApi('/song/url/v1', {
          'id': '${track.id}',
          'level': preferredQuality.level,
        });
        final parsed = _extractStreamFromJson(json, preferredQuality);
        if (parsed != null) return parsed;
      } catch (_) {}
    }

    return null;
  }

  Future<SongStreamInfo?> _tryResolveAtQuality(
    int songId,
    AudioQualityLevel quality,
  ) async {
    try {
      final json = await _postEapi('/api/song/enhance/player/url/v1', {
        'ids': jsonEncode([songId]),
        'level': quality.level,
        'encodeType': 'flac',
      });
      final stream = _extractStreamFromJson(json, quality);
      if (stream != null) return stream;
    } catch (_) {}

    try {
      final br = switch (quality) {
        AudioQualityLevel.hires || AudioQualityLevel.lossless => 999000,
        AudioQualityLevel.exhigh => 320000,
        AudioQualityLevel.higher => 192000,
        AudioQualityLevel.standard => 128000,
      };
      final json = await _postWeapi('/weapi/song/enhance/player/url', {
        'ids': jsonEncode([songId]),
        'br': br,
      });
      final stream = _extractStreamFromJson(json, quality);
      if (stream != null) return stream;
    } catch (_) {}

    return null;
  }

  SongStreamInfo? _extractStreamFromJson(
    Map<String, dynamic> json,
    AudioQualityLevel requested,
  ) {
    final data = json['data'];
    if (data is! List || data.isEmpty) return null;
    final first = data.first;
    if (first is! Map<String, dynamic>) return null;

    var rawUrl = first['url']?.toString().trim() ?? '';
    if (rawUrl.isEmpty) return null;
    if (rawUrl.startsWith('http://')) {
      rawUrl = 'https://${rawUrl.substring(7)}';
    }

    final levelStr = first['level']?.toString();
    final freeTrialInfo = first['freeTrialInfo'];
    return SongStreamInfo(
      url: rawUrl,
      quality: levelStr != null
          ? AudioQualityLevel.fromLevel(levelStr)
          : requested,
      bitrate: (first['br'] as num?)?.toInt() ?? 0,
      format: (first['type'] ?? first['encodeType'] ?? 'mp3').toString(),
      sizeBytes: (first['size'] as num?)?.toInt() ?? 0,
      isTrial: freeTrialInfo != null,
    );
  }

  @override
  Future<ParsedLyrics> fetchLyrics(
    Track track, {
    bool preferAmllTtml = true,
  }) async {
    final futures = <Future<Object?>>[
      _lyricsForTrack(track.id),
      if (preferAmllTtml) _amllClient.fetchForNeteaseId(track),
    ];

    final results = await Future.wait(futures);
    final neteaseParsed = results[0] as ParsedLyrics;
    final amllParsed = preferAmllTtml ? results[1] as ParsedLyrics? : null;

    // Prefer curated AMLL TTML word-synced lyrics when present, backfilling
    // translation/romaji from NetEase if the TTML file lacked them!
    if (amllParsed != null && !amllParsed.isEmpty) {
      if (!neteaseParsed.isEmpty) {
        final enriched = _mergeSecondaryTranslations(amllParsed, neteaseParsed);
        return enriched;
      }
      return amllParsed;
    }

    return neteaseParsed;
  }

  Future<ParsedLyrics> _lyricsForTrack(int id) async {
    final json = await _fetchNeteaseLyricsPayload(id);
    if (json == null) return ParsedLyrics.empty;
    return compute(_parseLyrics, json, debugLabel: 'music.wordTiming');
  }

  static ParsedLyrics _parseLyrics(Map<String, dynamic> neteaseJson) {
    String? block(String key) {
      final obj = neteaseJson[key];
      if (obj is Map<String, dynamic>) {
        return obj['lyric']?.toString();
      }
      return null;
    }

    String? contributor;
    final lyricUser = neteaseJson['lyricUser'];
    if (lyricUser is Map<String, dynamic>) {
      contributor = lyricUser['nickname']?.toString();
    }

    return LyricsParser.fromNeteasePayload(
      yrc: block('yrc'),
      lrc: block('lrc'),
      tlyric: block('tlyric'),
      romalrc: block('romalrc'),
      ytlrc: block('ytlrc'),
      yromalrc: block('yromalrc'),
      isInstrumental:
          neteaseJson['pureMusic'] == true || neteaseJson['nolyric'] == true,
      contributor: contributor,
    );
  }

  ParsedLyrics _mergeSecondaryTranslations(
    ParsedLyrics primary,
    ParsedLyrics fallback,
  ) {
    final hasAnyTrans = primary.lines.any((l) => l.translation != null);
    final hasAnyRoma = primary.lines.any((l) => l.romanization != null);
    if (hasAnyTrans && hasAnyRoma) return primary;

    final mergedLines = <LyricLine>[];
    for (final line in primary.lines) {
      String? trans = line.translation;
      String? roma = line.romanization;
      if (trans == null || roma == null) {
        final idx = fallback.activeLineIndex(line.startMs + 200);
        if (idx >= 0 && idx < fallback.lines.length) {
          final match = fallback.lines[idx];
          if ((match.startMs - line.startMs).abs() <= 900) {
            trans ??= match.translation;
            roma ??= match.romanization;
          }
        }
      }
      mergedLines.add(
        LyricLine(
          startMs: line.startMs,
          endMs: line.endMs,
          text: line.text,
          words: line.words,
          translation: trans,
          romanization: roma,
          backgroundVocal: line.backgroundVocal,
        ),
      );
    }
    return ParsedLyrics(
      lines: mergedLines,
      source: primary.source,
      contributor: primary.contributor ?? fallback.contributor,
    );
  }

  Future<Map<String, dynamic>?> _fetchNeteaseLyricsPayload(int songId) async {
    try {
      final json = await _postEapi('/api/song/lyric/v1', {
        'id': songId,
        'cp': false,
        'tv': 0,
        'lv': 0,
        'rv': 0,
        'kv': 0,
        'yv': 0,
        'ytv': 0,
        'yrv': 0,
      });
      if (json['lrc'] != null ||
          json['yrc'] != null ||
          json['nolyric'] == true) {
        return json;
      }
    } catch (_) {}

    try {
      final json = await _postWeapi('/weapi/song/lyric', {
        'id': songId,
        'lv': -1,
        'kv': -1,
        'tv': -1,
        'rv': -1,
      });
      if (json['lrc'] != null) return json;
    } catch (_) {}

    if (hasCustomApi) {
      try {
        return await _getCustomApi('/lyric/new', {'id': '$songId'});
      } catch (_) {}
    }
    return null;
  }

  @override
  Future<List<SongComment>> fetchHotComments(
    int songId, {
    int limit = 25,
  }) async {
    Map<String, dynamic> json;
    try {
      json = await _postWeapi('/weapi/v1/resource/comments/R_SO_4_$songId', {
        'rid': 'R_SO_4_$songId',
        'limit': limit,
        'offset': 0,
        'beforeTime': 0,
      });
    } catch (_) {
      if (!hasCustomApi) return const [];
      json = await _getCustomApi('/comment/music', {
        'id': '$songId',
        'limit': '$limit',
      });
    }

    final hot = (json['hotComments'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SongComment.fromNeteaseJson)
        .toList();
    if (hot.isNotEmpty) return hot;

    return (json['comments'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SongComment.fromNeteaseJson)
        .toList();
  }
}
