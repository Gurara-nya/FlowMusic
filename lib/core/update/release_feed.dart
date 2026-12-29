import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appBuildName;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pub_semver/pub_semver.dart';

import 'update_transport.dart';

enum UpdateTarget {
  android('Android.apk'),
  windows('Windows-x64.zip'),
  other('');

  const UpdateTarget(this.suffix);
  final String suffix;

  static UpdateTarget get current => Platform.isAndroid
      ? android
      : Platform.isWindows
      ? windows
      : other;
}

const repository = 'Gurara-nya/FlowMusic';
final releasesPage = Uri.https('github.com', '/$repository/releases');

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.digest,
    required this.size,
    required this.uri,
  });
  final String name, digest;
  final int size;
  final Uri uri;

  Future<bool> verifies(File file) async {
    if (!await file.exists() || await file.length() != size) return false;
    return await compute(
          _fileHash,
          file.path,
          debugLabel: 'music.verifyPackage',
        ) ==
        digest;
  }

  static Future<String> _fileHash(String path) async =>
      (await sha256.bind(File(path).openRead()).first).toString();
}

class FlowRelease {
  const FlowRelease._(this.version, this.notes, this.asset);
  final String version, notes;
  final ReleaseAsset? asset;
  Uri get page =>
      Uri.https('github.com', '/$repository/releases/tag/v$version');
  bool isNewerThan(String installed) =>
      Version.parse(version) > Version.parse(installed);

  /// Only the stable channel and the exact asset for this tag and platform.
  /// Download locations are derived here, never read from the release notes.
  factory FlowRelease.parse(Map<String, dynamic> json, UpdateTarget target) {
    final tag = json['tag_name'];
    if (tag is! String ||
        !RegExp(r'^v\d+\.\d+\.\d+$').hasMatch(tag) ||
        json['draft'] == true ||
        json['prerelease'] == true) {
      throw const FormatException('Invalid stable release');
    }
    final version = Version.parse(tag.substring(1)).toString();
    final pattern = RegExp(
      '^FlowMusic-${RegExp.escape(version)}-[0-9]+-${RegExp.escape(target.suffix)}\$',
    );
    final assets = json['assets'];
    ReleaseAsset? platformFile;
    if (target != UpdateTarget.other && assets is List) {
      for (final data in assets.whereType<Map<String, dynamic>>()) {
        final name = data['name'], size = data['size'], digest = data['digest'];
        if (name is! String ||
            !pattern.hasMatch(name) ||
            size is! int ||
            size <= 0 ||
            size > 512 * 1024 * 1024 ||
            digest is! String ||
            !RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest)) {
          continue;
        }
        if (platformFile != null) {
          throw const FormatException('Ambiguous release');
        }
        platformFile = ReleaseAsset(
          name: name,
          digest: digest.substring(7).toLowerCase(),
          size: size,
          uri: Uri.https(
            'github.com',
            '/$repository/releases/download/$tag/$name',
          ),
        );
      }
    }
    return FlowRelease._(
      version,
      (json['body'] as String? ?? '').trim(),
      platformFile,
    );
  }
}

final releaseFeedProvider = Provider<ReleaseFeed>(
  (ref) => ReleaseFeed(
    current: appBuildName ?? '1.10.0',
    target: UpdateTarget.current,
  ),
);

class ReleaseFeed {
  ReleaseFeed({
    required this.current,
    required this.target,
    this.temp = getTemporaryDirectory,
    this.client = createReleaseClient,
  });
  final String current;
  final UpdateTarget target;
  final Future<Directory> Function() temp;
  final http.Client Function() client;
  static final _api = Uri.https(
    'api.github.com',
    '/repos/$repository/releases/latest',
  );
  static final _manifest = Uri.https(
    'github.com',
    '/$repository/releases/latest/download/FlowMusic-update.json',
  );
  Map<String, String> get _headers => {'User-Agent': 'FlowMusic/$current'};

  Future<FlowRelease?> latest(http.Client transport) async {
    Future<FlowRelease> manifest() async => _read(
      await transport
          .get(_manifest, headers: _headers)
          .timeout(const Duration(seconds: 15)),
    );
    final http.Response response;
    try {
      response = await transport
          .get(
            _api,
            headers: {..._headers, 'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      return manifest();
    } on http.ClientException {
      return manifest();
    } on SocketException {
      return manifest();
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode == 403 ||
        response.statusCode == 429 ||
        response.statusCode >= 500) {
      return manifest();
    }
    final parsed = _read(response);
    if (parsed.isNewerThan(current) &&
        parsed.asset == null &&
        target != UpdateTarget.other) {
      // Some proxies omit the GitHub asset digest. Require the exact same
      // release tag from our published manifest before offering a download.
      try {
        final backup = await manifest();
        if (backup.version == parsed.version) return backup;
      } on Exception {
        /* Can still open the verified repository page. */
      }
    }
    return parsed;
  }

  FlowRelease _read(http.Response response) {
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 2 * 1024 * 1024) {
      throw const HttpException('Release metadata not available');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map<String, dynamic>) throw const FormatException();
    return FlowRelease.parse(data, target);
  }

  Future<File> download(
    http.Client transport,
    ReleaseAsset asset, {
    required bool Function() cancelled,
    required void Function(int bytes) progress,
    required VoidCallback onVerify,
  }) async {
    final root = await temp();
    final folder = await Directory(p.join(root.path, 'flowmusic-updates'))
        .create(recursive: true);
    final file = File(p.join(folder.path, asset.name));
    if (await asset.verifies(file)) return file;
    final part = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    try {
      final request = http.Request('GET', asset.uri)..headers.addAll(_headers);
      final response = await transport
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 ||
          (response.contentLength != null &&
              response.contentLength != asset.size)) {
        throw const HttpException('Wrong content length');
      }
      int count = 0;
      final sink = part.openWrite();
      final pace = Stopwatch()..start();
      try {
        await for (final bytes in response.stream.timeout(
          const Duration(seconds: 30),
        )) {
          if (cancelled()) throw const UpdateCancelled();
          count += bytes.length;
          if (count > asset.size) throw const FormatException('Oversize');
          sink.add(bytes);
          if (pace.elapsedMilliseconds >= 100 || count == asset.size) {
            await sink.flush();
            progress(count);
            pace.reset();
          }
        }
      } finally {
        await sink.close();
      }
      if (cancelled()) throw const UpdateCancelled();
      onVerify();
      if (!await asset.verifies(part)) throw const UpdateDamaged();
      if (cancelled()) throw const UpdateCancelled();
      return await part.rename(file.path);
    } finally {
      if (await part.exists()) await part.delete();
    }
  }
}

class UpdateCancelled implements Exception {
  const UpdateCancelled();
}

class UpdateDamaged implements Exception {
  const UpdateDamaged();
}
