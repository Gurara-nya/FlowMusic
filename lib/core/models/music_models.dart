import 'package:flutter/foundation.dart';

enum MusicPlatformId {
  netease('netease', '网易云音乐', '网易云');

  const MusicPlatformId(this.id, this.displayName, this.shortName);
  final String id;
  final String displayName;
  final String shortName;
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
  });

  final int id;
  final String name;
  final String? coverUrl;
  final String? artistName;
  final int? publishTime;
  final int? size;

  String? resizedCover([int px = 384]) => resizeNeteaseImage(coverUrl, px);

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
    return AlbumRef(
      id: _asInt(json['id']),
      name: (json['name'] ?? '未知专辑').toString(),
      coverUrl: _httpsOrNull(json['picUrl'] ?? json['blurPicUrl']),
      artistName: artist,
      publishTime: _asNullableInt(json['publishTime']),
      size: _asNullableInt(json['size']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'picUrl': coverUrl,
        'artist': artistName != null ? {'name': artistName} : null,
        'publishTime': publishTime,
        'size': size,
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
  });

  final int id;
  final String name;
  final List<ArtistRef> artists;
  final AlbumRef album;
  final int durationMs;
  final int fee;
  final String? alias;
  final MusicPlatformId platform;

  String get artistNames =>
      artists.isEmpty ? '未知歌手' : artists.map((a) => a.name).join(' / ');

  String? get coverUrl => album.coverUrl;

  String? resizedCover([int px = 384]) => album.resizedCover(px);

  Duration get duration => Duration(milliseconds: durationMs);

  bool get isVipTrack => fee == 1 || fee == 4;

  String get formattedDuration {
    // Match the transport's elapsed second and total duration.
    final totalSec = durationMs ~/ 1000;
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  factory Track.fromNeteaseJson(Map<String, dynamic> raw) {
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
        ? AlbumRef.fromJson(rawAlbum)
        : const AlbumRef(id: 0, name: '单曲');

    // Personalized newsong sometimes places picUrl at outer level
    if (album.coverUrl == null && raw['picUrl'] != null) {
      album = AlbumRef(
        id: album.id,
        name: album.name,
        coverUrl: _httpsOrNull(raw['picUrl']),
        artistName: album.artistName,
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

  String? resizedCover([int px = 420]) => resizeNeteaseImage(coverUrl, px);

  String get subtitle {
    if (updateFrequency != null && updateFrequency!.isNotEmpty) {
      return updateFrequency!;
    }
    if (trackCount > 0 && creatorName != null && creatorName!.isNotEmpty) {
      return '$creatorName · $trackCount 首';
    }
    if (trackCount > 0) return '$trackCount 首';
    if (creatorName != null && creatorName!.isNotEmpty) return creatorName!;
    return '精选歌单';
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
  });

  final int id;
  final String title;
  final String subtitle;
  final String? coverUrl;
  final String? description;
  final List<Track> tracks;
  final bool isAlbum;

  String? resizedCover([int px = 512]) => resizeNeteaseImage(coverUrl, px);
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
  });

  final String url;
  final AudioQualityLevel quality;
  final int bitrate;
  final String format;
  final int sizeBytes;
  final bool isTrial;

  String get badgeText {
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

String? resizeNeteaseImage(String? raw, int size) {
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
