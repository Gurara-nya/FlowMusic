import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/lyric_models.dart';
import '../models/music_models.dart';

/// Fetches curated word-by-word TTML lyrics from AMLL TTML DB mirrors
/// (`amll-ttml-db`, CC0-1.0) keyed directly by NetEase song ID.
class AmllLyricsClient {
  const AmllLyricsClient(this._httpClient);

  final http.Client _httpClient;

  static const List<String> _mirrors = [
    'https://amlldb.bikonoo.com/ncm-lyrics/',
    'https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main/ncm-lyrics/',
  ];

  Future<ParsedLyrics?> fetchForNeteaseId(Track track) async {
    if (track.id <= 0) return null;
    for (final base in _mirrors) {
      try {
        final uri = Uri.parse('$base${track.id}.ttml');
        final resp = await _httpClient
            .get(
              uri,
              headers: const {
                'User-Agent': 'FlowMusic/1.0',
                'Accept': 'application/ttml+xml, application/xml, text/xml',
              },
            )
            .timeout(const Duration(seconds: 4));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final xml = utf8.decode(resp.bodyBytes, allowMalformed: true);
          if (!xml.contains('<tt')) continue;
          final parsed = LyricsParser.fromAmllTtml(xml);
          if (parsed != null && !parsed.isEmpty) {
            return parsed;
          }
        }
      } catch (_) {
        // Try next mirror silently
      }
    }
    return null;
  }
}
