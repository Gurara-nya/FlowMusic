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
    this.albumIntro,
    this.draft,
    this.breakSecond,
    this.playCount = 0,
    this.likeCount = 0,
    this.commentCount = 0,
    this.publishedAt,
    this.categoryTitle,
    this.headSkipSec,
    this.tailSkipSec,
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
  final String? albumIntro;
  final String? draft;
  final int? breakSecond;
  final int playCount;
  final int likeCount;
  final int commentCount;
  final String? publishedAt;
  final String? categoryTitle;
  final int? headSkipSec;
  final int? tailSkipSec;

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
      albumIntro: raw['albumIntro']?.toString(),
      draft: raw['draft']?.toString(),
      breakSecond: _asNullableInt(raw['breakSecond']),
      playCount: _asInt(raw['playCount']),
      likeCount: _asInt(raw['likeCount']),
      commentCount: _asInt(raw['commentCount']),
      publishedAt: raw['publishedAt']?.toString(),
      categoryTitle: raw['categoryTitle']?.toString(),
      headSkipSec: _asNullableInt(raw['headSkipSec']),
      tailSkipSec: _asNullableInt(raw['tailSkipSec']),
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
        if (albumIntro != null && albumIntro!.isNotEmpty)
          'albumIntro': albumIntro,
        if (draft != null && draft!.isNotEmpty) 'draft': draft,
        if (breakSecond != null) 'breakSecond': breakSecond,
        if (playCount > 0) 'playCount': playCount,
        if (likeCount > 0) 'likeCount': likeCount,
        if (commentCount > 0) 'commentCount': commentCount,
        if (publishedAt != null && publishedAt!.isNotEmpty)
          'publishedAt': publishedAt,
        if (categoryTitle != null && categoryTitle!.isNotEmpty)
          'categoryTitle': categoryTitle,
        if (headSkipSec != null && headSkipSec! > 0) 'headSkipSec': headSkipSec,
        if (tailSkipSec != null && tailSkipSec! > 0) 'tailSkipSec': tailSkipSec,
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
    this.anchorUid,
    this.description,
    this.updateFrequency,
    this.categoryTitle,
    this.rankLabel,
    this.isFinished,
    this.score,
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
  final int? anchorUid;
  final String? description;
  final String? updateFrequency;
  final String? categoryTitle;
  final String? rankLabel;
  final bool? isFinished;
  final double? score;
  final bool isLikedList;
  final bool isChart;
  final bool isAlbum;
  final bool isVip;
  final bool isPaid;
  final MusicPlatformId platform;

  String? resizedCover([int px = 420]) =>
      resizePlatformImage(coverUrl, px, platform: platform);

  String? get cornerBadge {
    if (platform != MusicPlatformId.ximalaya) return null;
    if (isVip) return 'VIP';
    if (isPaid) return '精品';
    if (score != null && score! >= 8.5) return '${score!.toStringAsFixed(1)}分';
    if (isFinished == true) return '完结';
    return null;
  }

  String get subtitle {
    if (updateFrequency != null && updateFrequency!.isNotEmpty) {
      return updateFrequency!;
    }
    final unit = platform == MusicPlatformId.ximalaya ? '集' : '首';
    final parts = <String>[
      if (rankLabel != null && rankLabel!.isNotEmpty) rankLabel!,
      if (creatorName != null && creatorName!.isNotEmpty) creatorName!,
      if (trackCount > 0) '$trackCount $unit',
      if (platform == MusicPlatformId.ximalaya && playCount >= 10000)
        formatCompactCount(playCount),
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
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

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (coverUrl != null) 'coverUrl': coverUrl,
    'trackCount': trackCount,
    'playCount': playCount,
    if (creatorName != null) 'creatorName': creatorName,
    if (anchorUid != null) 'anchorUid': anchorUid,
    if (description != null) 'description': description,
    if (updateFrequency != null) 'updateFrequency': updateFrequency,
    if (categoryTitle != null) 'categoryTitle': categoryTitle,
    if (rankLabel != null) 'rankLabel': rankLabel,
    if (isFinished != null) 'isFinished': isFinished,
    if (score != null) 'score': score,
    if (isLikedList) 'isLikedList': true,
    if (isChart) 'isChart': true,
    if (isAlbum) 'isAlbum': true,
    if (isVip) 'isVip': true,
    if (isPaid) 'isPaid': true,
    'platform': platform.id,
  };

  factory PlaylistSummary.fromCacheJson(Map<String, dynamic> json) {
    final platform = MusicPlatformId.fromId(json['platform']?.toString());
    final rawCover = json['coverUrl'] ?? json['picUrl'] ?? json['coverImgUrl'];
    return PlaylistSummary(
      id: _asInt(json['id']),
      name: (json['name'] ?? '未命名').toString(),
      coverUrl: platform == MusicPlatformId.ximalaya
          ? normalizeXimalayaImage(rawCover)
          : _httpsOrNull(rawCover),
      trackCount: _asInt(json['trackCount']),
      playCount: _asInt(json['playCount']),
      creatorName: json['creatorName']?.toString(),
      anchorUid: _asNullableInt(json['anchorUid']),
      description: json['description']?.toString(),
      updateFrequency: json['updateFrequency']?.toString(),
      categoryTitle: json['categoryTitle']?.toString(),
      rankLabel: json['rankLabel']?.toString(),
      isFinished: json['isFinished'] is bool ? json['isFinished'] as bool : null,
      score: (json['score'] as num?)?.toDouble(),
      isLikedList: json['isLikedList'] == true,
      isChart: json['isChart'] == true,
      isAlbum: json['isAlbum'] == true,
      isVip: json['isVip'] == true,
      isPaid: json['isPaid'] == true,
      platform: platform,
    );
  }
}

@immutable
class NeteaseCloudHistoryEntry {
  const NeteaseCloudHistoryEntry({
    required this.track,
    required this.playedAtMs,
  });

  final Track track;
  final int playedAtMs;

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'playedAtMs': playedAtMs,
  };

  factory NeteaseCloudHistoryEntry.fromJson(Map<String, dynamic> json) {
    final trackJson = json['track'] is Map<String, dynamic>
        ? json['track'] as Map<String, dynamic>
        : json;
    return NeteaseCloudHistoryEntry(
      track: Track.fromNeteaseJson(trackJson),
      playedAtMs: _asInt(json['playedAtMs'] ?? json['playTime']),
    );
  }
}

@immutable
class AnchorSummary {
  const AnchorSummary({
    required this.uid,
    required this.nickname,
    this.avatarUrl,
    this.description,
    this.followersCount = 0,
    this.tracksCount = 0,
    this.albumsCount = 0,
    this.isVerified = false,
    this.anchorGrade = 0,
  });

  final int uid;
  final String nickname;
  final String? avatarUrl;
  final String? description;
  final int followersCount;
  final int tracksCount;
  final int albumsCount;
  final bool isVerified;
  final int anchorGrade;

  String? resizedAvatar([int px = 256]) =>
      resizePlatformImage(avatarUrl, px, platform: MusicPlatformId.ximalaya);

  String get statsLine {
    final parts = <String>[
      if (followersCount > 0) '${formatCompactCount(followersCount)}粉丝',
      if (albumsCount > 0) '$albumsCount 张专辑',
      if (tracksCount > 0) '$tracksCount 条声音',
    ];
    return parts.isEmpty ? '喜马拉雅创作者' : parts.join(' · ');
  }
}

@immutable
class AnchorDetailData {
  const AnchorDetailData({
    required this.profile,
    this.albums = const [],
    this.tracks = const [],
  });

  final AnchorSummary profile;
  final List<PlaylistSummary> albums;
  final List<Track> tracks;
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
    this.outline,
    this.sellingPoint,
    this.produceTeam,
    this.updateDate,
    this.isFinished,
    this.playCount = 0,
    this.subscribeCount = 0,
    this.tags = const [],
    this.anchor,
    this.relatedAlbums = const [],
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
  final String? outline;
  final String? sellingPoint;
  final String? produceTeam;
  final String? updateDate;
  final bool? isFinished;
  final int playCount;
  final int subscribeCount;
  final List<String> tags;
  final AnchorSummary? anchor;
  final List<PlaylistSummary> relatedAlbums;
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
    String? outline,
    String? sellingPoint,
    String? produceTeam,
    String? updateDate,
    bool? isFinished,
    int? playCount,
    int? subscribeCount,
    List<String>? tags,
    AnchorSummary? anchor,
    List<PlaylistSummary>? relatedAlbums,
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
      outline: outline ?? this.outline,
      sellingPoint: sellingPoint ?? this.sellingPoint,
      produceTeam: produceTeam ?? this.produceTeam,
      updateDate: updateDate ?? this.updateDate,
      isFinished: isFinished ?? this.isFinished,
      playCount: playCount ?? this.playCount,
      subscribeCount: subscribeCount ?? this.subscribeCount,
      tags: tags ?? this.tags,
      anchor: anchor ?? this.anchor,
      relatedAlbums: relatedAlbums ?? this.relatedAlbums,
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
    this.headSkipSec,
    this.tailSkipSec,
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
  final int? headSkipSec;
  final int? tailSkipSec;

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
    this.replyCount = 0,
    this.replies = const [],
  });

  final int id;
  final String content;
  final String userName;
  final String? avatarUrl;
  final int likedCount;
  final String timeText;
  final int replyCount;
  final List<SongComment> replies;

  factory SongComment.fromNeteaseJson(Map<String, dynamic> json) {
    final user = json['user'] as Map<String, dynamic>?;
    final timeStr = json['timeStr']?.toString();
    String resolvedTime = timeStr ?? '';
    if (resolvedTime.isEmpty && json['time'] != null) {
      final dt = DateTime.fromMillisecondsSinceEpoch(_asInt(json['time']));
      resolvedTime =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    final beReplied = json['beReplied'] as List?;
    final replies = <SongComment>[
      if (beReplied != null)
        for (final r in beReplied.whereType<Map<String, dynamic>>())
          if ((r['content'] ?? '').toString().trim().isNotEmpty)
            SongComment(
              id: _asInt(r['beRepliedCommentId']),
              content: (r['content'] ?? '').toString().trim(),
              userName:
                  ((r['user'] as Map<String, dynamic>?)?['nickname'] ?? '云村听众')
                      .toString(),
              avatarUrl: _httpsOrNull(
                (r['user'] as Map<String, dynamic>?)?['avatarUrl'],
              ),
              likedCount: 0,
              timeText: '',
            ),
    ];
    return SongComment(
      id: _asInt(json['commentId']),
      content: (json['content'] ?? '').toString().trim(),
      userName: (user?['nickname'] ?? '云村听众').toString(),
      avatarUrl: _httpsOrNull(user?['avatarUrl']),
      likedCount: _asInt(json['likedCount']),
      timeText: resolvedTime,
      replyCount: replies.length,
      replies: replies,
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
class SearchSuggestBundle {
  const SearchSuggestBundle({
    this.albums = const [],
    this.keywords = const [],
  });

  final List<PlaylistSummary> albums;
  final List<String> keywords;

  bool get isEmpty => albums.isEmpty && keywords.isEmpty;
}

@immutable
class SearchResultBundle {
  const SearchResultBundle({
    this.tracks = const [],
    this.playlists = const [],
    this.albums = const [],
    this.anchors = const [],
  });

  final List<Track> tracks;
  final List<PlaylistSummary> playlists;
  final List<AlbumRef> albums;
  final List<AnchorSummary> anchors;
}

@immutable
class XimalayaSubcategory {
  const XimalayaSubcategory({
    required this.code,
    required this.displayName,
  });

  final String code;
  final String displayName;
}

@immutable
class XimalayaMetaOption {
  const XimalayaMetaOption({
    required this.groupId,
    required this.groupName,
    required this.id,
    required this.displayName,
  });

  final int groupId;
  final String groupName;
  final int id;
  final String displayName;

  String get token => '${groupId}_$id';
}

@immutable
class XimalayaFilterGroup {
  const XimalayaFilterGroup({
    required this.id,
    required this.name,
    this.options = const [],
  });

  final int id;
  final String name;
  final List<XimalayaMetaOption> options;
}

@immutable
class XimalayaCategoryMetadata {
  const XimalayaCategoryMetadata({
    required this.categoryId,
    required this.pinyin,
    required this.displayName,
    this.subcategoryCode = '',
    this.subcategories = const [],
    this.filterGroups = const [],
    this.hotWords = const [],
  });

  final int categoryId;
  final String pinyin;
  final String displayName;
  final String subcategoryCode;
  final List<XimalayaSubcategory> subcategories;
  final List<XimalayaFilterGroup> filterGroups;
  final List<String> hotWords;
}

@immutable
class XimalayaCategoryPage {
  const XimalayaCategoryPage({
    this.albums = const [],
    this.total = 0,
    this.page = 1,
    this.pageSize = 24,
  });

  final List<PlaylistSummary> albums;
  final int total;
  final int page;
  final int pageSize;

  bool get hasMore {
    if (albums.isEmpty) return false;
    if (total > 0) return page * pageSize < total;
    return albums.length >= pageSize;
  }
}

@immutable
class XimalayaHomeChannelSection {
  const XimalayaHomeChannelSection({
    required this.title,
    required this.categoryName,
    this.categoryId,
    this.albums = const [],
  });

  final String title;
  final String categoryName;
  final int? categoryId;
  final List<PlaylistSummary> albums;
}

@immutable
class XimalayaSearchFilter {
  const XimalayaSearchFilter({
    this.condition = 'relation',
    this.freeOnly = false,
    this.finishedOnly = false,
    this.categoryId,
  });

  /// 'relation' (综合), 'play' (最多播放), 'recent' (最近更新)
  final String condition;
  final bool freeOnly;
  final bool finishedOnly;
  final int? categoryId;

  bool get isDefault =>
      condition == 'relation' &&
      !freeOnly &&
      !finishedOnly &&
      categoryId == null;

  XimalayaSearchFilter copyWith({
    String? condition,
    bool? freeOnly,
    bool? finishedOnly,
    int? categoryId,
    bool clearCategory = false,
  }) => XimalayaSearchFilter(
    condition: condition ?? this.condition,
    freeOnly: freeOnly ?? this.freeOnly,
    finishedOnly: finishedOnly ?? this.finishedOnly,
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is XimalayaSearchFilter &&
          condition == other.condition &&
          freeOnly == other.freeOnly &&
          finishedOnly == other.finishedOnly &&
          categoryId == other.categoryId;

  @override
  int get hashCode =>
      Object.hash(condition, freeOnly, finishedOnly, categoryId);
}

String formatClockSeconds(int totalSeconds) {
  final sec = totalSeconds < 0 ? 0 : totalSeconds;
  final h = sec ~/ 3600;
  final m = (sec % 3600) ~/ 60;
  final s = sec % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

String formatCompactCount(int count) {
  if (count >= 100000000) {
    return '${(count / 100000000).toStringAsFixed(1)}亿';
  }
  if (count >= 1000000) {
    return '${(count / 10000).round()}万';
  }
  if (count >= 10000) {
    return '${(count / 10000).toStringAsFixed(1)}万';
  }
  return '$count';
}

final RegExp _xmLegacyThumbSuffix = RegExp(
  r'_(?:mobile|web)_(?:small|medium|meduim|large)(?=\.(?:jpg|jpeg|png|webp)$)',
  caseSensitive: false,
);

String? normalizeXimalayaImage(Object? value) {
  if (value == null) return null;
  var s = value.toString().trim();
  if (s.isEmpty) return null;
  final bangIdx = s.indexOf('!op_type=');
  if (bangIdx > 0) {
    s = s.substring(0, bangIdx);
  }
  if (s.startsWith('//')) {
    s = 'https:$s';
  } else if (s.startsWith('http://')) {
    s = 'https://${s.substring(7)}';
  } else if (!s.startsWith('https://')) {
    s = s.startsWith('/')
        ? 'https://imagev2.xmcdn.com$s'
        : 'https://imagev2.xmcdn.com/$s';
  }
  // Legacy fdfs.xmcdn.com returns 404 over HTTPS; imagev2.xmcdn.com serves all group/storages assets over HTTPS with CDN resizing.
  if (s.startsWith('https://fdfs.xmcdn.com/')) {
    s = 'https://imagev2.xmcdn.com/${s.substring('https://fdfs.xmcdn.com/'.length)}';
  }
  if (s.startsWith('https://imagev2.xmcdn.com/')) {
    s = s.replaceFirst(_xmLegacyThumbSuffix, '');
  }
  return s;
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
    final base = normalizeXimalayaImage(raw);
    if (base == null) return null;
    if (base.startsWith('https://imagev2.xmcdn.com/') &&
        !base.endsWith('.gif') &&
        !base.endsWith('.svg')) {
      // Quantize to 256 / 512 so list cards, detail hero, mini-player and
      // full player share one canonical CoverSource + ImageCache entry.
      final px = size <= 256 ? 256 : 512;
      return '$base!op_type=3&columns=$px&rows=$px';
    }
    return base;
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
