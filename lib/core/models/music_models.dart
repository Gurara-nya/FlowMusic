import 'package:flutter/foundation.dart';

enum MusicPlatformId {
  netease('netease', '网易云音乐', '网易云'),
  ximalaya('ximalaya', '喜马拉雅', '喜马拉雅');

  const MusicPlatformId(this.id, this.displayName, this.shortName);
  final String id;
  final String displayName;
  final String shortName;

  static MusicPlatformId fromId(String? raw) {
    for (final p in MusicPlatformId.values) {
      if (p.id == raw) return p;
    }
    return MusicPlatformId.netease;
  }
}

enum AudioQualityLevel {
  standard('standard', '标准', '128k'),
  higher('higher', '较高', '192k'),
  exhigh('exhigh', '极高', '320k'),
  lossless('lossless', '无损', 'FLAC'),
  hires('hires', 'Hi-Res', '24bit');

  const AudioQualityLevel(this.level, this.label, this.badge);
  final String level;
  final String label;
  final String badge;

  static AudioQualityLevel fromLevel(String? raw) {
    for (final q in AudioQualityLevel.values) {
      if (q.level == raw) return q;
    }
    return AudioQualityLevel.exhigh;
  }
}

@immutable
class ArtistRef {
  const ArtistRef({
    required this.id,
    required this.name,
    this.avatarUrl,
  });

  final int id;
  final String name;
  final String? avatarUrl;

  factory ArtistRef.fromJson(Map<String, dynamic> json) {
    return ArtistRef(
      id: _asInt(json['id']),
      name: (json['name'] ?? '未知歌手').toString(),
      avatarUrl: _httpsOrNull(json['picUrl'] ?? json['img1v1Url']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'picUrl': avatarUrl,
      };
}

@immutable
class AlbumRef {
  const AlbumRef({
    required this.id,
    required this.name,
    this.coverUrl,
    this.artistName,
    this.publishTime,
    this.size,
    this.platform = MusicPlatformId.netease,
  });

  final int id;
  final String name;
  final String? coverUrl;
  final String? artistName;
  final int? publishTime;
  final int? size;
  final MusicPlatformId platform;

  String? resizedCover([int px = 384]) =>
      resizePlatformImage(coverUrl, px, platform: platform);

  factory AlbumRef.fromJson(Map<String, dynamic> json) {
    String? artist;
    final artistObj = json['artist'];
    if (artistObj is Map<String, dynamic>) {
      artist = artistObj['name']?.toString();
    } else if (json['artists'] is List && (json['artists'] as List).isNotEmpty) {
      final first = (json['artists'] as List).first;
      if (first is Map<String, dynamic>) {
        artist = first['name']?.toString();
      }
    }
    final platform = MusicPlatformId.fromId(json['platform']?.toString());
    return AlbumRef(
      id: _asInt(json['id']),
      name: (json['name'] ?? '未知专辑').toString(),
      coverUrl: platform == MusicPlatformId.ximalaya
          ? normalizeXimalayaImage(json['picUrl'] ?? json['blurPicUrl'])
          : _httpsOrNull(json['picUrl'] ?? json['blurPicUrl']),
      artistName: artist,
      publishTime: _asNullableInt(json['publishTime']),
      size: _asNullableInt(json['size']),
      platform: platform,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'picUrl': coverUrl,
        'artist': artistName != null ? {'name': artistName} : null,
        'publishTime': publishTime,
        'size': size,
        'platform': platform.id,
      };
}

@immutable
class Track {
  const Track({
    required this.id,
    required this.name,
    required this.artists,
    required this.album,
    required this.durationMs,
    this.fee = 0,
    this.alias,
    this.platform = MusicPlatformId.netease,
    this.orderNo,
    this.isPaid = false,
    this.isFree = true,
    this.isVipFree = false,
    this.isAuthorized = true,
    this.intro,
    this.breakSecond,
  });

  final int id;
  final String name;
  final List<ArtistRef> artists;
  final AlbumRef album;
  final int durationMs;
  final int fee;
  final String? alias;
  final MusicPlatformId platform;
  final int? orderNo;
  final bool isPaid;
  final bool isFree;
  final bool isVipFree;
  final bool isAuthorized;
  final String? intro;
  final int? breakSecond;

  String get artistNames => artists.isEmpty
      ? (platform == MusicPlatformId.ximalaya ? '未知主播' : '未知歌手')
      : artists.map((a) => a.name).join(' / ');

  String? get coverUrl => album.coverUrl;

  String? resizedCover([int px = 384]) =>
      resizePlatformImage(album.coverUrl, px, platform: platform);

  Duration get duration => Duration(milliseconds: durationMs);

  bool get isVipTrack => platform == MusicPlatformId.ximalaya
      ? ((isPaid || isVipFree) && !isFree)
      : (fee == 1 || fee == 4);

  String? get accessBadge {
    if (platform == MusicPlatformId.ximalaya) {
      if (isVipFree && !isFree) return 'VIP';
      if (isPaid && !isFree) return '付费';
      if ((isPaid || isVipFree) && isFree) return '试听';
      return null;
    }
    return isVipTrack ? 'VIP' : null;
  }

  String get formattedDuration {
    // Match the transport's elapsed second and total duration.
    final totalSec = durationMs ~/ 1000;
    if (platform == MusicPlatformId.ximalaya && totalSec >= 3600) {
      final h = totalSec ~/ 3600;
      final m = (totalSec % 3600) ~/ 60;
      final s = totalSec % 60;
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  factory Track.fromNeteaseJson(Map<String, dynamic> raw) {
    final platform = MusicPlatformId.fromId(raw['platform']?.toString());
    final json = raw['song'] is Map<String, dynamic>
        ? raw['song'] as Map<String, dynamic>
        : raw;

    final rawArtists = (json['ar'] ?? json['artists']) as List?;
    final artists = rawArtists == null
        ? const <ArtistRef>[]
        : rawArtists
            .whereType<Map<String, dynamic>>()
            .map(ArtistRef.fromJson)
            .toList();

    final rawAlbum = (json['al'] ?? json['album']);
    AlbumRef album = rawAlbum is Map<String, dynamic>
        ? AlbumRef.fromJson({
            ...rawAlbum,
            if (rawAlbum['platform'] == null) 'platform': platform.id,
          })
        : AlbumRef(
            id: 0,
            name: platform == MusicPlatformId.ximalaya ? '单集' : '单曲',
            platform: platform,
          );

    // Personalized newsong sometimes places picUrl at outer level
    if (album.coverUrl == null && raw['picUrl'] != null) {
      album = AlbumRef(
        id: album.id,
        name: album.name,
        coverUrl: platform == MusicPlatformId.ximalaya
            ? normalizeXimalayaImage(raw['picUrl'])
            : _httpsOrNull(raw['picUrl']),
        artistName: album.artistName,
        platform: platform,
      );
    }

    String? alias;
    final aliaList = (json['alia'] ?? json['alias']) as List?;
    if (aliaList != null && aliaList.isNotEmpty) {
      alias = aliaList.first?.toString();
    }

    return Track(
      id: _asInt(raw['id'] ?? json['id']),
      name: (raw['name'] ?? json['name'] ?? '未知歌曲').toString(),
      artists: artists,
      album: album,
      durationMs: _asInt(json['dt'] ?? json['duration']),
      fee: _asInt(json['fee']),
      alias: alias,
      platform: platform,
      orderNo: _asNullableInt(raw['orderNo']),
      isPaid: raw['isPaid'] == true,
      isFree: raw['isFree'] != false,
      isVipFree: raw['isVipFree'] == true,
      isAuthorized: raw['isAuthorized'] != false,
      intro: raw['intro']?.toString(),
      breakSecond: _asNullableInt(raw['breakSecond']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ar': artists.map((e) => e.toJson()).toList(),
        'al': album.toJson(),
        'dt': durationMs,
        'fee': fee,
        'alia': alias != null ? [alias] : const [],
        'platform': platform.id,
        if (orderNo != null) 'orderNo': orderNo,
        if (isPaid) 'isPaid': true,
        if (!isFree) 'isFree': false,
        if (isVipFree) 'isVipFree': true,
        if (!isAuthorized) 'isAuthorized': false,
        if (intro != null && intro!.isNotEmpty) 'intro': intro,
        if (breakSecond != null) 'breakSecond': breakSecond,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track && id == other.id && platform == other.platform;

  @override
  int get hashCode => Object.hash(id, platform);
}

@immutable
class PlaylistSummary {
  const PlaylistSummary({
    required this.id,
    required this.name,
    this.coverUrl,
    this.trackCount = 0,
    this.playCount = 0,
    this.creatorName,
    this.description,
    this.updateFrequency,
    this.isLikedList = false,
    this.isChart = false,
    this.isAlbum = false,
    this.isVip = false,
    this.isPaid = false,
    this.platform = MusicPlatformId.netease,
  });

  final int id;
  final String name;
  final String? coverUrl;
  final int trackCount;
  final int playCount;
  final String? creatorName;
  final String? description;
  final String? updateFrequency;
  final bool isLikedList;
  final bool isChart;
  final bool isAlbum;
  final bool isVip;
  final bool isPaid;
  final MusicPlatformId platform;

  String? resizedCover([int px = 420]) =>
      resizePlatformImage(coverUrl, px, platform: platform);

  String get subtitle {
    if (updateFrequency != null && updateFrequency!.isNotEmpty) {
      return updateFrequency!;
    }
    final unit = platform == MusicPlatformId.ximalaya ? '集' : '首';
    if (trackCount > 0 && creatorName != null && creatorName!.isNotEmpty) {
      return '$creatorName · $trackCount $unit';
    }
    if (trackCount > 0) return '$trackCount $unit';
    if (creatorName != null && creatorName!.isNotEmpty) return creatorName!;
    return platform == MusicPlatformId.ximalaya ? '精选专辑' : '精选歌单';
  }

  factory PlaylistSummary.fromNeteaseJson(
    Map<String, dynamic> json, {
    bool isChart = false,
  }) {
    String? creator;
    int specialType = _asInt(json['specialType']);
    if (json['creator'] is Map<String, dynamic>) {
      creator = (json['creator'] as Map<String, dynamic>)['nickname']
          ?.toString();
    }
    final name = (json['name'] ?? '未命名歌单').toString();
    return PlaylistSummary(
      id: _asInt(json['id']),
      name: name,
      coverUrl: _httpsOrNull(
        json['picUrl'] ?? json['coverImgUrl'] ?? json['ImgUrl'],
      ),
      trackCount: _asInt(json['trackCount']),
      playCount: _asInt(json['playCount'] ?? json['playcount']),
      creatorName: creator,
      description:
          (json['copywriter'] ?? json['description'])?.toString().trim(),
      updateFrequency: json['updateFrequency']?.toString(),
      isLikedList: specialType == 5 || name.endsWith('喜欢的音乐'),
      isChart: isChart || json['ToplistType'] != null,
    );
  }
}

@immutable
class CollectionDetailData {
  const CollectionDetailData({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.coverUrl,
    this.description,
    this.isAlbum = false,
    this.platform = MusicPlatformId.netease,
    this.totalTrackCount,
    this.pageNum = 1,
    this.pageSize = 30,
    this.ascending = true,
    this.isSubscribed,
    this.lastPlayTrackId,
  });

  final int id;
  final String title;
  final String subtitle;
  final String? coverUrl;
  final String? description;
  final List<Track> tracks;
  final bool isAlbum;
  final MusicPlatformId platform;
  final int? totalTrackCount;
  final int pageNum;
  final int pageSize;
  final bool ascending;
  final bool? isSubscribed;
  final int? lastPlayTrackId;

  int get effectiveTotalCount => totalTrackCount ?? tracks.length;
  bool get hasMorePages =>
      totalTrackCount != null && tracks.length < totalTrackCount!;

  String? resizedCover([int px = 512]) =>
      resizePlatformImage(coverUrl, px, platform: platform);

  CollectionDetailData copyWith({
    String? title,
    String? subtitle,
    String? coverUrl,
    String? description,
    List<Track>? tracks,
    bool? isAlbum,
    int? totalTrackCount,
    int? pageNum,
    int? pageSize,
    bool? ascending,
    bool? isSubscribed,
    int? lastPlayTrackId,
  }) {
    return CollectionDetailData(
      id: id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      coverUrl: coverUrl ?? this.coverUrl,
      description: description ?? this.description,
      tracks: tracks ?? this.tracks,
      isAlbum: isAlbum ?? this.isAlbum,
      platform: platform,
      totalTrackCount: totalTrackCount ?? this.totalTrackCount,
      pageNum: pageNum ?? this.pageNum,
      pageSize: pageSize ?? this.pageSize,
      ascending: ascending ?? this.ascending,
      isSubscribed: isSubscribed ?? this.isSubscribed,
      lastPlayTrackId: lastPlayTrackId ?? this.lastPlayTrackId,
    );
  }
}

@immutable
class SongStreamInfo {
  const SongStreamInfo({
    required this.url,
    required this.quality,
    this.bitrate = 0,
    this.format = 'mp3',
    this.sizeBytes = 0,
    this.isTrial = false,
    this.isLocked = false,
    this.lockReason,
    this.customBadge,
  });

  final String url;
  final AudioQualityLevel quality;
  final int bitrate;
  final String format;
  final int sizeBytes;
  final bool isTrial;
  final bool isLocked;
  final String? lockReason;
  final String? customBadge;

  String get badgeText {
    if (customBadge != null && customBadge!.isNotEmpty) return customBadge!;
    final fmt = format.toUpperCase();
    if (quality == AudioQualityLevel.hires) return 'Hi-Res';
    if (quality == AudioQualityLevel.lossless || fmt == 'FLAC') return '无损 FLAC';
    if (bitrate >= 300000) return '极高 320k';
    if (bitrate >= 180000) return '较高 192k';
    return quality.label;
  }
}

@immutable
class SongComment {
  const SongComment({
    required this.id,
    required this.content,
    required this.userName,
    required this.likedCount,
    required this.timeText,
    this.avatarUrl,
  });

  final int id;
  final String content;
  final String userName;
  final String? avatarUrl;
  final int likedCount;
  final String timeText;

  factory SongComment.fromNeteaseJson(Map<String, dynamic> json) {
    final user = json['user'] as Map<String, dynamic>?;
    final timeStr = json['timeStr']?.toString();
    String resolvedTime = timeStr ?? '';
    if (resolvedTime.isEmpty && json['time'] != null) {
      final dt = DateTime.fromMillisecondsSinceEpoch(_asInt(json['time']));
      resolvedTime =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    return SongComment(
      id: _asInt(json['commentId']),
      content: (json['content'] ?? '').toString().trim(),
      userName: (user?['nickname'] ?? '云村听众').toString(),
      avatarUrl: _httpsOrNull(user?['avatarUrl']),
      likedCount: _asInt(json['likedCount']),
      timeText: resolvedTime,
    );
  }
}

@immutable
class NeteaseAccountProfile {
  const NeteaseAccountProfile({
    required this.userId,
    required this.nickname,
    this.avatarUrl,
    this.signature,
    this.vipType = 0,
  });

  final int userId;
  final String nickname;
  final String? avatarUrl;
  final String? signature;
  final int vipType;

  bool get isVip => vipType > 0;

  factory NeteaseAccountProfile.fromJson(Map<String, dynamic> json) {
    return NeteaseAccountProfile(
      userId: _asInt(json['userId']),
      nickname: (json['nickname'] ?? '网易云用户').toString(),
      avatarUrl: _httpsOrNull(json['avatarUrl']),
      signature: json['signature']?.toString(),
      vipType: _asInt(json['vipType']),
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'nickname': nickname,
        'avatarUrl': avatarUrl,
        'signature': signature,
        'vipType': vipType,
      };
}

@immutable
class XimalayaAccountProfile {
  const XimalayaAccountProfile({
    required this.uid,
    required this.nickname,
    this.avatarUrl,
    this.isVip = false,
  });

  final int uid;
  final String nickname;
  final String? avatarUrl;
  final bool isVip;

  factory XimalayaAccountProfile.fromJson(Map<String, dynamic> json) {
    return XimalayaAccountProfile(
      uid: _asInt(json['uid'] ?? json['userId']),
      nickname: (json['nickname'] ?? json['nickName'] ?? '喜马拉雅听友').toString(),
      avatarUrl: normalizeXimalayaImage(
        json['avatarUrl'] ?? json['logoPic'] ?? json['mobileSmallPic'],
      ),
      isVip: json['isVip'] == true || _asInt(json['vipType']) > 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'nickname': nickname,
        'avatarUrl': avatarUrl,
        'isVip': isVip,
      };
}

@immutable
class SearchResultBundle {
  const SearchResultBundle({
    this.tracks = const [],
    this.playlists = const [],
    this.albums = const [],
  });

  final List<Track> tracks;
  final List<PlaylistSummary> playlists;
  final List<AlbumRef> albums;
}

String? normalizeXimalayaImage(Object? value) {
  if (value == null) return null;
  var s = value.toString().trim();
  if (s.isEmpty) return null;
  final bangIdx = s.indexOf('!op_type=');
  if (bangIdx > 0) {
    s = s.substring(0, bangIdx);
  }
  if (s.startsWith('//')) {
    return 'https:$s';
  }
  if (s.startsWith('http://')) {
    return 'https://${s.substring(7)}';
  }
  if (s.startsWith('https://')) {
    return s;
  }
  if (s.startsWith('/')) {
    return 'https://imagev2.xmcdn.com$s';
  }
  return 'https://imagev2.xmcdn.com/$s';
}

String? resizePlatformImage(
  String? raw,
  int size, {
  MusicPlatformId platform = MusicPlatformId.netease,
}) {
  if (platform == MusicPlatformId.ximalaya ||
      (raw != null &&
          (raw.contains('xmcdn.com') ||
              raw.startsWith('storages/') ||
              raw.startsWith('group')))) {
    return normalizeXimalayaImage(raw);
  }
  return resizeNeteaseImage(raw, size);
}

String? resizeNeteaseImage(String? raw, int size) {
  if (raw != null &&
      (raw.contains('xmcdn.com') ||
          raw.startsWith('//') ||
          raw.startsWith('storages/') ||
          raw.startsWith('group'))) {
    return normalizeXimalayaImage(raw);
  }
  final https = _httpsOrNull(raw);
  if (https == null) return null;
  if (https.contains('126.net') && !https.contains('param=')) {
    final sep = https.contains('?') ? '&' : '?';
    return '$https${sep}param=${size}y$size';
  }
  return https;
}

String? _httpsOrNull(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  if (s.startsWith('http://')) {
    return 'https://${s.substring(7)}';
  }
  return s;
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

int? _asNullableInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}
