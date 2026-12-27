import 'dart:async';
import 'dart:io' show HttpStatus;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

/// Encoded covers are shared by the displayed image, palette and system
/// player. Keeping a small window of source bytes avoids both a second
/// request and a synchronous round trip from a live GPU texture.
class CoverSource {
  CoverSource({http.Client? client, this.byteBudget = 6 * 1024 * 1024})
    : _client = client ?? http.Client();
  static final shared = CoverSource();

  final http.Client _client;
  final int byteBudget;
  final _recent = <String, Uint8List>{};
  final _pending = <String, Future<Uint8List>>{};
  int _size = 0;

  Future<Uint8List> bytes(String url) {
    final hit = _recent.remove(url);
    if (hit != null) {
      _recent[url] = hit;
      return SynchronousFuture(hit);
    }
    return _pending.putIfAbsent(
      url,
      () => _fetch(url).whenComplete(() {
        _pending.remove(url);
      }),
    );
  }

  Future<Uint8List> _fetch(String url) async {
    final uri = Uri.base.resolve(url);
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != HttpStatus.ok || response.bodyBytes.isEmpty) {
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: uri,
      );
    }
    final data = response.bodyBytes;
    if (data.length <= byteBudget) {
      _recent[url] = data;
      _size += data.length;
      while (_size > byteBudget || _recent.length > 32) {
        _size -= _recent.remove(_recent.keys.first)!.length;
      }
    }
    return data;
  }

  void evict(String url) {
    _size -= _recent.remove(url)?.length ?? 0;
  }

  void clear() {
    _size = 0;
    _recent.clear();
  }
}

/// Preserve Flutter's normal NetworkImage cache keys and frame decoding.
/// A cached thumbnail can be promoted into the player without a blank frame.
class CoverImage extends ImageProvider<NetworkImage> {
  CoverImage(this.url, {CoverSource? source})
    : source = source ?? CoverSource.shared;

  final String url;
  final CoverSource source;

  @override
  Future<NetworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(NetworkImage(url));

  @override
  ImageStreamCompleter loadImage(
    NetworkImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _decode(key, decode),
    scale: key.scale,
  );

  Future<ui.Codec> _decode(
    NetworkImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      final data = await source.bytes(url);
      return await decode(await ui.ImmutableBuffer.fromUint8List(data));
    } catch (_) {
      source.evict(url);
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CoverImage &&
      other.url == url &&
      identical(other.source, source);

  @override
  int get hashCode => Object.hash(source, url);
}
