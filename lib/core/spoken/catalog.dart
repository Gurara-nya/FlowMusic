import 'dart:convert';

import 'ximalaya_site.dart';

enum CatalogKind { home, search, album, sound, subscriptions }

CatalogKind? catalogKind(Uri url) {
  if (!XmSite.playbackPage(url)) return null;
  if (url.path == '/' || url.path.isEmpty) return CatalogKind.home;
  if (url.path == '/my/subscribed') return CatalogKind.subscriptions;
  if (url.pathSegments.length == 2 &&
      url.pathSegments.first == 'search' &&
      url.pathSegments.last.trim().isNotEmpty) {
    return CatalogKind.search;
  }
  final page = XmSite.reference(url);
  if (page == null) return null;
  return page.kind == SpokenKind.album ? CatalogKind.album : CatalogKind.sound;
}

bool canReadCatalog(Uri url) => catalogKind(url) != null;

/// Values are limited to visible catalogue fields. A media resource, login
/// query, arbitrary link, tracking parameter or script is never a display ID.
SpokenRef? parseSpokenKey(Object? key) {
  if (key is! String ||
      !RegExp(r'^(album|sound)/[1-9]\d{0,14}$').hasMatch(key)) {
    return null;
  }
  return XmSite.reference(Uri.https('www.ximalaya.com', '/$key'));
}

String? spokenArt(Object? value) {
  if (value is! String || value.length > 1800) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      !RegExp(r'^(image[a-z0-9-]*|fdfs|pic)\.(xmcdn\.com|ximalaya\.com)$')
          .hasMatch(uri.host) ||
      uri.path.length < 2 ||
      RegExp(
        r'\.(?:m3u8|m4a|mp3|mp4|aac|flac)$',
        caseSensitive: false,
      ).hasMatch(uri.path)) {
    return null;
  }
  return Uri(scheme: uri.scheme, host: uri.host, path: uri.path).toString();
}

String cleanLabel(Object? raw, {int limit = 110}) {
  if (raw is! String || raw.length > 8192) return '';
  final value = raw.trim().replaceAll(
    RegExp(r'[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069\s]+'),
    ' ',
  );
  if (value.contains('://')) return '';
  return String.fromCharCodes(value.runes.take(limit));
}

Duration parseClock(Object? value) {
  if (value is! String ||
      !RegExp(r'^(?:\d{1,3}:)?\d{1,3}:[0-5]\d$').hasMatch(value)) {
    return Duration.zero;
  }
  final parts = value.split(':').map(int.parse).toList();
  if (parts.length == 3 && parts[1] >= 60) return Duration.zero;
  return Duration(seconds: parts.fold(0, (sum, n) => sum * 60 + n));
}

class SpokenEntry {
  const SpokenEntry({
    required this.page,
    required this.title,
    this.subtitle = '',
    this.cover,
    this.duration = Duration.zero,
    this.canPlay = false,
  });
  final SpokenRef page;
  final String title, subtitle;
  final String? cover;
  final Duration duration;
  final bool canPlay;
  static SpokenEntry? fromRow(Object? data) {
    if (data is! Map) return null;
    final key = parseSpokenKey(data['key']);
    final title = cleanLabel(data['title']);
    if (key == null || title.isEmpty) return null;
    return SpokenEntry(
      page: key,
      title: title,
      subtitle: cleanLabel(data['subtitle'], limit: 64),
      cover: spokenArt(data['image']),
      duration: parseClock(data['duration']),
      canPlay: data['play'] == true,
    );
  }
}

Map? spokenMap(Object? raw) {
  try {
    for (var i = 0; i < 2 && raw is String; i++) {
      if (raw.length > 512 * 1024) return null;
      raw = jsonDecode(raw);
    }
    return raw is Map ? raw : null;
  } on FormatException {
    return null;
  }
}

class SpokenCatalog {
  const SpokenCatalog({
    required this.kind,
    required this.title,
    required this.entries,
    this.page,
    this.cover,
    this.summary = '',
    this.subtitle = '',
    this.hasMore = false,
    this.hasPrevious = false,
    this.canPlay = false,
    this.countLabel = '',
  });
  final CatalogKind kind;
  final SpokenRef? page;
  final String title, subtitle, summary, countLabel;
  final List<SpokenEntry> entries;
  final String? cover;
  final bool hasMore, hasPrevious, canPlay;
  List<SpokenEntry> get albums => entries
      .where((e) => e.page.kind == SpokenKind.album)
      .toList(growable: false);
  List<SpokenEntry> get episodes => entries
      .where((e) => e.page.kind == SpokenKind.episode)
      .toList(growable: false);

  static SpokenCatalog? decode(Object? value, Uri origin) {
    final kind = catalogKind(origin);
    if (kind == null) return null;
    final json = spokenMap(value);
    if (json == null || json['kind'] != kind.name) return null;
    final page = XmSite.reference(origin);
    if (parseSpokenKey(json['key']) != page) return null;
    final label = cleanLabel(json['label']);
    if (kind == CatalogKind.search &&
        label != cleanLabel(origin.pathSegments.last)) {
      return null;
    }
    final seen = <SpokenRef>{?page};
    final list = json['rows'];
    final entries = <SpokenEntry>[];
    if (list is List) {
      for (final row in list.take(240)) {
        final item = SpokenEntry.fromRow(row);
        if (item != null && seen.add(item.page)) entries.add(item);
      }
    }
    final title = cleanLabel(json['title']);
    return SpokenCatalog(
      kind: kind,
      page: page,
      title: title.isNotEmpty
          ? title
          : switch (kind) {
              CatalogKind.home => '喜马拉雅',
              CatalogKind.subscriptions => '我的订阅',
              CatalogKind.search => label,
              CatalogKind.album => '专辑',
              CatalogKind.sound => '单集',
            },
      subtitle: cleanLabel(json['subtitle'], limit: 80),
      summary: cleanLabel(json['summary'], limit: 460),
      countLabel: cleanLabel(json['countLabel'], limit: 26),
      cover: spokenArt(json['image']),
      entries: List.unmodifiable(entries),
      hasMore: json['more'] == true,
      hasPrevious: json['previous'] == true,
      canPlay: json['play'] == true,
    );
  }
}
