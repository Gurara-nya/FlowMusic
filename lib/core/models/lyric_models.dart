import 'package:flutter/foundation.dart';

enum LyricsSourceKind {
  amllTtml('AMLL 逐字'),
  neteaseYrc('网易云逐字'),
  neteaseLrc('网易云歌词'),
  plainIntro('节目简介'),
  none('纯音乐 / 暂无');

  const LyricsSourceKind(this.label);
  final String label;
}

@immutable
class LyricWord {
  const LyricWord({
    required this.startMs,
    required this.durationMs,
    required this.text,
  });

  final int startMs;
  final int durationMs;
  final String text;

  int get endMs => startMs + durationMs;

  double progressAt(int positionMs) {
    if (positionMs <= startMs) return 0.0;
    if (durationMs <= 0 || positionMs >= endMs) return 1.0;
    return ((positionMs - startMs) / durationMs).clamp(0.0, 1.0);
  }
}

@immutable
class LyricLine {
  const LyricLine({
    required this.startMs,
    required this.endMs,
    required this.text,
    this.words = const [],
    this.translation,
    this.romanization,
    this.backgroundVocal,
  });

  final int startMs;
  final int endMs;
  final String text;
  final List<LyricWord> words;
  final String? translation;
  final String? romanization;
  final String? backgroundVocal;

  bool get isWordSynced => words.isNotEmpty;
  int get durationMs => (endMs - startMs).clamp(0, 600000);
}

@immutable
class ParsedLyrics {
  const ParsedLyrics({
    required this.lines,
    required this.source,
    this.isInstrumental = false,
    this.contributor,
  });

  final List<LyricLine> lines;
  final LyricsSourceKind source;
  final bool isInstrumental;
  final String? contributor;

  static const ParsedLyrics empty = ParsedLyrics(
    lines: [],
    source: LyricsSourceKind.none,
  );

  bool get isEmpty => lines.isEmpty;
  bool get isPlainIntro => source == LyricsSourceKind.plainIntro;

  /// Binary-searches the active lyric line index for [positionMs].
  int activeLineIndex(int positionMs) {
    if (lines.isEmpty) return -1;
    if (positionMs < lines.first.startMs) return -1;

    int low = 0;
    int high = lines.length - 1;
    int answer = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].startMs <= positionMs) {
        answer = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return answer;
  }
}

/// Multi-format lyric parser supporting:
/// 1. NetEase YRC word-by-word format (`[12450,3210](12450,310,0)海(12760,400,0)浪...`)
/// 2. Standard LRC (`[00:12.45]海浪...`, including multi-tag lines)
/// 3. Aligned secondary tracks (`tlyric` translation & `romalrc` romanization)
/// 4. AMLL TTML XML (`<p begin="..." end="..."><span begin="..." end="...">...`)
class LyricsParser {
  LyricsParser._();

  static final RegExp _yrcLineHeader = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  static final RegExp _yrcWordToken = RegExp(
    r'\((\d+),(\d+),\d+\)([^\(\r\n]*)',
  );
  static final RegExp _lrcTimeTag = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[\.:](\d{1,3}))?\]',
  );

  static final RegExp _creditNoisePattern = RegExp(
    r'^(作词|作曲|编曲|制作人|混音|母带|录音|监制|统筹|出品|OP|SP|词|曲)\s*[:：]',
    caseSensitive: false,
  );

  static ParsedLyrics fromNeteasePayload({
    String? yrc,
    String? lrc,
    String? tlyric,
    String? romalrc,
    String? ytlrc,
    String? yromalrc,
    bool isInstrumental = false,
    String? contributor,
  }) {
    if (isInstrumental) {
      return const ParsedLyrics(
        lines: [],
        source: LyricsSourceKind.none,
        isInstrumental: true,
      );
    }

    final transMap = _parseTimedTextMap(ytlrc?.isNotEmpty == true ? ytlrc : tlyric);
    final romaMap = _parseTimedTextMap(
      yromalrc?.isNotEmpty == true ? yromalrc : romalrc,
    );

    if (yrc != null && yrc.trim().isNotEmpty) {
      final yrcLines = _parseYrc(yrc, transMap: transMap, romaMap: romaMap);
      if (yrcLines.isNotEmpty) {
        return ParsedLyrics(
          lines: yrcLines,
          source: LyricsSourceKind.neteaseYrc,
          contributor: contributor,
        );
      }
    }

    if (lrc != null && lrc.trim().isNotEmpty) {
      final lrcLines = _parseLrc(lrc, transMap: transMap, romaMap: romaMap);
      if (lrcLines.isNotEmpty) {
        return ParsedLyrics(
          lines: lrcLines,
          source: LyricsSourceKind.neteaseLrc,
          contributor: contributor,
        );
      }
    }

    return ParsedLyrics.empty;
  }

  static List<LyricLine> _parseYrc(
    String rawYrc, {
    required List<_TimedEntry> transMap,
    required List<_TimedEntry> romaMap,
  }) {
    final parsed = <_DraftLine>[];
    for (final rawLine in rawYrc.split(RegExp(r'\r?\n'))) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty || trimmed.startsWith('{')) continue;

      final match = _yrcLineHeader.firstMatch(trimmed);
      if (match == null) continue;

      final startMs = int.tryParse(match.group(1)!) ?? 0;
      final durationMs = int.tryParse(match.group(2)!) ?? 0;
      final body = match.group(3) ?? '';

      final words = <LyricWord>[];
      final buffer = StringBuffer();
      for (final wm in _yrcWordToken.allMatches(body)) {
        final wStart = int.tryParse(wm.group(1)!) ?? startMs;
        final wDur = int.tryParse(wm.group(2)!) ?? 0;
        final wText = wm.group(3) ?? '';
        if (wText.isEmpty) continue;
        words.add(LyricWord(startMs: wStart, durationMs: wDur, text: wText));
        buffer.write(wText);
      }

      final fullText = (words.isEmpty ? body : buffer.toString()).trim();
      if (fullText.isEmpty) continue;
      if (parsed.length < 6 && _creditNoisePattern.hasMatch(fullText)) {
        continue;
      }

      parsed.add(
        _DraftLine(
          startMs: startMs,
          endMs: startMs + (durationMs > 0 ? durationMs : 3500),
          text: fullText,
          words: words,
        ),
      );
    }

    parsed.sort((a, b) => a.startMs.compareTo(b.startMs));
    return _finalizeLines(parsed, transMap: transMap, romaMap: romaMap);
  }

  static List<LyricLine> _parseLrc(
    String rawLrc, {
    required List<_TimedEntry> transMap,
    required List<_TimedEntry> romaMap,
  }) {
    final entries = _parseTimedTextMap(rawLrc);
    if (entries.isEmpty) return const [];

    final drafts = <_DraftLine>[];
    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry.text.isEmpty) continue;
      if (drafts.length < 6 && _creditNoisePattern.hasMatch(entry.text)) {
        continue;
      }
      final nextStart = i + 1 < entries.length
          ? entries[i + 1].timeMs
          : entry.timeMs + 4500;
      drafts.add(
        _DraftLine(
          startMs: entry.timeMs,
          endMs: nextStart > entry.timeMs ? nextStart : entry.timeMs + 4000,
          text: entry.text,
          words: const [],
        ),
      );
    }
    return _finalizeLines(drafts, transMap: transMap, romaMap: romaMap);
  }

  static List<_TimedEntry> _parseTimedTextMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    final list = <_TimedEntry>[];

    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      // Support both [mm:ss.xxx] and [startMs,durMs] secondary lyric lines
      final yrcMatch = _yrcLineHeader.firstMatch(trimmed);
      if (yrcMatch != null && !trimmed.contains(':')) {
        final ms = int.tryParse(yrcMatch.group(1)!) ?? 0;
        final text = (yrcMatch.group(3) ?? '')
            .replaceAll(RegExp(r'\(\d+,\d+,\d+\)'), '')
            .trim();
        if (text.isNotEmpty && text != '//') {
          list.add(_TimedEntry(ms, text));
        }
        continue;
      }

      final matches = _lrcTimeTag.allMatches(trimmed).toList();
      if (matches.isEmpty) continue;

      final content = trimmed.substring(matches.last.end).trim();
      if (content.isEmpty || content == '//') continue;

      for (final m in matches) {
        final min = int.tryParse(m.group(1)!) ?? 0;
        final sec = int.tryParse(m.group(2)!) ?? 0;
        final fracRaw = m.group(3) ?? '0';
        int ms = 0;
        if (fracRaw.length == 1) {
          ms = (int.tryParse(fracRaw) ?? 0) * 100;
        } else if (fracRaw.length == 2) {
          ms = (int.tryParse(fracRaw) ?? 0) * 10;
        } else {
          ms = int.tryParse(fracRaw.substring(0, 3)) ?? 0;
        }
        final totalMs = min * 60000 + sec * 1000 + ms;
        list.add(_TimedEntry(totalMs, content));
      }
    }

    list.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return list;
  }

  static List<LyricLine> _finalizeLines(
    List<_DraftLine> drafts, {
    required List<_TimedEntry> transMap,
    required List<_TimedEntry> romaMap,
  }) {
    final result = <LyricLine>[];
    for (int i = 0; i < drafts.length; i++) {
      final d = drafts[i];
      final nextStart =
          i + 1 < drafts.length ? drafts[i + 1].startMs : d.endMs;
      final trans = _nearestSecondary(transMap, d.startMs, nextStart);
      final roma = _nearestSecondary(romaMap, d.startMs, nextStart);
      result.add(
        LyricLine(
          startMs: d.startMs,
          endMs: d.endMs,
          text: d.text,
          words: d.words,
          translation: (trans != null && trans != d.text) ? trans : null,
          romanization: roma,
        ),
      );
    }
    return result;
  }

  static String? _nearestSecondary(
    List<_TimedEntry> entries,
    int lineStartMs,
    int nextLineStartMs,
  ) {
    if (entries.isEmpty) return null;
    _TimedEntry? best;
    int bestDiff = 999999;
    for (final e in entries) {
      final diff = (e.timeMs - lineStartMs).abs();
      if (diff <= 650 && diff < bestDiff) {
        best = e;
        bestDiff = diff;
      } else if (e.timeMs > nextLineStartMs + 700) {
        break;
      }
    }
    return best?.text;
  }

  /// Parses AMLL TTML XML word-synced lyrics (`amll-ttml-db`).
  static ParsedLyrics? fromAmllTtml(String xml) {
    if (!xml.contains('<tt') || !xml.contains('<p')) return null;

    final pRegex = RegExp(
      r'<p\b([^>]*)>([\s\S]*?)<\/p>',
      caseSensitive: false,
    );
    final spanRegex = RegExp(
      r'<span\b([^>]*)>([\s\S]*?)<\/span>',
      caseSensitive: false,
    );

    final lines = <LyricLine>[];
    for (final pm in pRegex.allMatches(xml)) {
      final pAttrs = pm.group(1) ?? '';
      final pInner = pm.group(2) ?? '';

      final lineBegin = _parseTtmlTimestamp(_attrValue(pAttrs, 'begin'));
      final lineEnd = _parseTtmlTimestamp(_attrValue(pAttrs, 'end'));
      if (lineBegin == null) continue;

      String? translation;
      String? romanization;
      String? bgVocal;
      final words = <LyricWord>[];
      final mainTextBuffer = StringBuffer();

      int cursor = 0;
      for (final sm in spanRegex.allMatches(pInner)) {
        // Preserve inline inter-span spaces while stripping XML formatting newlines/indentation
        if (sm.start > cursor) {
          final gap = _unescapeXml(
            pInner
                .substring(cursor, sm.start)
                .replaceAll(RegExp(r'<[^>]+>'), '')
                .replaceAll(RegExp(r'[\r\n]+\s*'), ''),
          );
          if (gap.isNotEmpty && words.isNotEmpty) {
            final prev = words.removeLast();
            words.add(
              LyricWord(
                startMs: prev.startMs,
                durationMs: prev.durationMs,
                text: '${prev.text}$gap',
              ),
            );
            mainTextBuffer.write(gap);
          }
        }
        cursor = sm.end;

        final sAttrs = sm.group(1) ?? '';
        final sInner = sm.group(2) ?? '';
        final role = _attrValue(sAttrs, 'ttm:role') ?? _attrValue(sAttrs, 'role');

        if (role == 'x-translation') {
          translation = _cleanXmlText(sInner).trim();
          continue;
        }
        if (role == 'x-roman') {
          romanization = _cleanXmlText(sInner).trim();
          continue;
        }
        if (role == 'x-bg') {
          bgVocal = _cleanXmlText(sInner).trim();
          continue;
        }

        final wText = _unescapeXml(sInner.replaceAll(RegExp(r'<[^>]+>'), ''));
        if (wText.isEmpty) continue;
        final wBegin =
            _parseTtmlTimestamp(_attrValue(sAttrs, 'begin')) ?? lineBegin;
        final wEnd =
            _parseTtmlTimestamp(_attrValue(sAttrs, 'end')) ??
            (wBegin + 280);
        words.add(
          LyricWord(
            startMs: wBegin,
            durationMs: (wEnd - wBegin).clamp(1, 60000),
            text: wText,
          ),
        );
        mainTextBuffer.write(wText);
      }

      String lineText = mainTextBuffer.toString().trim();
      if (lineText.isEmpty) {
        lineText = _cleanXmlText(pInner).trim();
      }
      if (lineText.isEmpty) continue;

      final resolvedEnd =
          lineEnd ??
          (words.isNotEmpty ? words.last.endMs : lineBegin + 3500);
      lines.add(
        LyricLine(
          startMs: lineBegin,
          endMs: resolvedEnd > lineBegin ? resolvedEnd : lineBegin + 3000,
          text: lineText,
          words: words,
          translation: translation,
          romanization: romanization,
          backgroundVocal: bgVocal,
        ),
      );
    }

    if (lines.isEmpty) return null;
    lines.sort((a, b) => a.startMs.compareTo(b.startMs));
    return ParsedLyrics(
      lines: lines,
      source: LyricsSourceKind.amllTtml,
    );
  }

  static String? _attrValue(String attrs, String name) {
    final pattern = RegExp('$name\\s*=\\s*["\']([^"\']+)["\']');
    return pattern.firstMatch(attrs)?.group(1);
  }

  static int? _parseTtmlTimestamp(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final s = raw.trim();
    if (s.endsWith('ms')) {
      final v = double.tryParse(s.substring(0, s.length - 2));
      return v?.round();
    }
    if (s.endsWith('s')) {
      final v = double.tryParse(s.substring(0, s.length - 1));
      return v != null ? (v * 1000.0).round() : null;
    }
    final parts = s.split(':');
    if (parts.length == 3) {
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts[1]) ?? 0;
      final sec = double.tryParse(parts[2]) ?? 0.0;
      return h * 3600000 + m * 60000 + (sec * 1000.0).round();
    }
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]) ?? 0;
      final sec = double.tryParse(parts[1]) ?? 0.0;
      return m * 60000 + (sec * 1000.0).round();
    }
    final sec = double.tryParse(s);
    return sec != null ? (sec * 1000.0).round() : null;
  }

  static String _cleanXmlText(String input) =>
      _unescapeXml(input.replaceAll(RegExp(r'<[^>]+>'), ''));

  static String _unescapeXml(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'");
  }

  /// Cleans HTML or plain-text episode/album descriptions into readable lines.
  static ParsedLyrics parsePlainIntro(String? raw) {
    if (raw == null || raw.trim().isEmpty) return ParsedLyrics.empty;
    var text = raw
        .replaceAll(
          RegExp(r'<\s*li\b[^>]*>', caseSensitive: false),
          '\n• ',
        )
        .replaceAll(
          RegExp(r'<\s*(?:br|p|div|tr|h[1-6]|blockquote|section)\b[^>]*>', caseSensitive: false),
          '\n',
        )
        .replaceAll(
          RegExp(r'</\s*(?:p|div|li|tr|h[1-6]|blockquote|section)\s*>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&rdquo;', '”')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rsquo;', '’')
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&hellip;', '…')
        .replaceAll('&middot;', '·')
        .replaceAll('&#39;', "'")
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return (code != null && code > 0 && code <= 0x10FFFF)
              ? String.fromCharCode(code)
              : '';
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return (code != null && code > 0 && code <= 0x10FFFF)
              ? String.fromCharCode(code)
              : '';
        });
    text = _unescapeXml(text);
    final lines = <LyricLine>[];
    for (final rawLine in text.split(RegExp(r'[\r\n]+'))) {
      final cleaned = rawLine.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (cleaned.isNotEmpty && cleaned != '•') {
        lines.add(LyricLine(startMs: 0, endMs: 0, text: cleaned));
      }
    }
    if (lines.isEmpty) return ParsedLyrics.empty;
    return ParsedLyrics(lines: lines, source: LyricsSourceKind.plainIntro);
  }
}

class _TimedEntry {
  const _TimedEntry(this.timeMs, this.text);
  final int timeMs;
  final String text;
}

class _DraftLine {
  const _DraftLine({
    required this.startMs,
    required this.endMs,
    required this.text,
    required this.words,
  });

  final int startMs;
  final int endMs;
  final String text;
  final List<LyricWord> words;
}
