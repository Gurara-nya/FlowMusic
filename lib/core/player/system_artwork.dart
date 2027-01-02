import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;
import 'package:path_provider/path_provider.dart';

import '../../design_system/cover_source.dart';
import '../models/music_models.dart';

/// Only the current media item needs a local file. Queue entries never carry
/// a bitmap or a signed source URL.
class SystemArtwork {
  SystemArtwork({
    CoverSource? source,
    Future<Directory> Function() temporaryDirectory = getTemporaryDirectory,
  }) : _source = source ?? CoverSource.shared,
       _directory = temporaryDirectory;

  static final _shared = SystemArtwork();
  static Future<Uri?> forTrack(Track track) => _shared.resolve(track);
  static Future<Uri?> peekCachedForTrack(Track track) =>
      _shared.peekCached(track.resizedCover(512));

  final CoverSource _source;
  final Future<Directory> Function() _directory;
  final _writing = <String, Future<Uri?>>{};

  Future<Uri?> resolve(Track track) async {
    return resolveImage(track.resizedCover(512));
  }

  /// Returns an existing local disk-cached cover URI without performing any
  /// network fetch, suitable for fast MediaBrowser / Android Auto listings.
  Future<Uri?> peekCached(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final root = await _directory();
      final folder = Directory('${root.path}/flowmusic-now-playing');
      if (!await folder.exists()) return null;
      final id = sha256.convert(utf8.encode(url));
      final base = '${folder.path}/$id';
      for (final ext in const ['png', 'jpg']) {
        final file = File('$base.$ext');
        if (await file.exists() && await file.length() > 0) {
          return file.uri;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<Uri?> forSpokenCover(String? url) => _shared.resolveImage(url);

  Future<Uri?> resolveImage(String? url) async {
    if (url == null || url.isEmpty) return null;
    final pending = _writing[url];
    if (pending != null) return pending;
    final result = _save(url);
    _writing[url] = result;
    try {
      return await result;
    } finally {
      _writing.remove(url);
    }
  }

  Future<Uri?> _save(String url) async {
    final root = await _directory();
    final folder = await Directory('${root.path}/flowmusic-now-playing')
        .create(recursive: true);
    final id = sha256.convert(utf8.encode(url));
    final base = '${folder.path}/$id';
    // PNG includes the files from earlier versions.
    for (final ext in ['png', 'jpg']) {
      final file = File('$base.$ext');
      if (await file.exists() && await file.length() > 0) {
        await file.setLastModified(DateTime.now());
        return file.uri;
      }
    }
    final original = await _source.bytes(url);
    final cover = await compute(
      _thumbnail,
      original,
      debugLabel: 'music.systemCover',
    );
    if (cover == null) {
      _source.evict(url);
      return null;
    }
    // Never expose a partially written image to a lock-screen reader.
    final temp = File('$base.part');
    await temp.writeAsBytes(cover.bytes);
    final file = await temp.rename('$base.${cover.ext}');
    _trim(folder).ignore();
    return file.uri;
  }

  /// This worker never touches the rendered Flutter image. Most URLs
  /// already return a 512px JPEG or PNG and need no pixel conversion.
  static ({Uint8List bytes, String ext})? _thumbnail(Uint8List data) {
    final decoder = image.findDecoderForData(data);
    if (decoder == null) return null;
    final info = decoder.startDecode(data);
    if (info == null || info.width < 1 || info.height < 1) return null;
    final longest = math.max(info.width, info.height);
    if (longest <= 512) {
      if (decoder is image.JpegDecoder) return (bytes: data, ext: 'jpg');
      if (decoder is image.PngDecoder && info.numFrames == 1) {
        return (bytes: data, ext: 'png');
      }
    }
    final decoded = decoder.decodeFrame(0);
    if (decoded == null) return null;
    final small = longest <= 512
        ? decoded
        : image.copyResize(
            decoded,
            width: info.width >= info.height ? 512 : null,
            height: info.height > info.width ? 512 : null,
            interpolation: image.Interpolation.average,
          );
    return (bytes: image.encodePng(small, singleFrame: true), ext: 'png');
  }

  // Only files created by this cache are eligible for eviction.
  static Future<void> _trim(Directory folder) async {
    final pattern = RegExp(r'^[0-9a-f]{64}\.(?:png|jpg)$');
    final entries = <(File, DateTime)>[];
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is File && pattern.hasMatch(entry.uri.pathSegments.last)) {
        entries.add((entry, await entry.lastModified()));
      }
    }
    entries.sort((a, b) => b.$2.compareTo(a.$2));
    for (final (file, modified) in entries.skip(12)) {
      if (await file.lastModified() == modified) await file.delete();
    }
  }
}
