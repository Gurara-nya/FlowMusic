import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

http.Client createReleaseClient() =>
    Platform.isAndroid ? AndroidUpdateClient() : http.Client();

/// Only used by the GitHub release feed. Android 7.0 shipped before ISRG Root
/// X1 was widely available. Keep the standard chain, host and expiry checks.
/// Other operating systems and all music / account requests are unaffected.
class AndroidUpdateClient extends http.BaseClient {
  AndroidUpdateClient({this.root = _legacyRoot});
  final Future<Uint8List?> Function() root;
  static const _channel = MethodChannel('com.gurara.flowmusic/updates');

  static Future<Uint8List?> _legacyRoot() async {
    try {
      return await _channel.invokeMethod<Uint8List>('legacyUpdateRoot');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<http.Client>? _pending;
  http.Client? _active;
  bool _closed = false;

  Future<http.Client> _open() async {
    final anchor = await root();
    if (_closed) throw http.ClientException('Update request cancelled');
    if (anchor == null) return _active = http.Client();
    final context = SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(anchor);
    return _active = IOClient(HttpClient(context: context));
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    if (_closed ||
        request.method != 'GET' ||
        url.scheme != 'https' ||
        url.port != 443 ||
        url.userInfo.isNotEmpty ||
        (url.host != 'api.github.com' && url.host != 'github.com')) {
      throw http.ClientException('Invalid update request');
    }
    final client = await (_pending ??= _open());
    if (_closed) throw http.ClientException('Update request cancelled');
    return client.send(request);
  }

  @override
  void close() {
    _closed = true;
    _active?.close();
  }
}
