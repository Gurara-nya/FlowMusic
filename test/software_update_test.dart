import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flowmusic/core/update/release_feed.dart';
import 'package:flowmusic/core/update/update_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../tool/release_manifest.dart';

final image = utf8.encode('FlowMusic upgrade fixture');
Map<String, dynamic> release({String version = '1.10.0', String? checksum}) => {
  'tag_name': 'v$version',
  'body': '\n音效调整\n\n修复故障',
  'assets': [
    for (final suffix in ['Windows-x64.zip', 'Android.apk'])
      {
        'name': 'FlowMusic-$version-19-$suffix',
        'size': image.length,
        'digest': 'sha256:${checksum ?? sha256.convert(image)}',
      },
  ],
};

void main() {
  test('select by platform and compare versions numerically', () {
    final android = FlowRelease.parse(release(), UpdateTarget.android);
    expect(android.isNewerThan('1.9.9'), true);
    expect(android.isNewerThan('1.10.0'), false);
    expect(android.isNewerThan('2.0.0'), false);
    expect(android.asset?.name, endsWith('Android.apk'));
    expect(
      FlowRelease.parse(release(), UpdateTarget.windows).asset?.name,
      endsWith('Windows-x64.zip'),
    );
    expect(FlowRelease.parse(release(), UpdateTarget.other).asset, isNull);
    expect(android.asset!.uri.host, 'github.com');
    expect(
      android.asset!.uri.path,
      '/Gurara-nya/FlowMusic/releases/download/v1.10.0/FlowMusic-1.10.0-19-Android.apk',
    );
    for (final invalid in ['1.2.3-beta', '../2.0.0', '1.2', '2.1.4/other']) {
      expect(
        () =>
            FlowRelease.parse(release(version: invalid), UpdateTarget.android),
        throwsFormatException,
      );
    }
    expect(
      () => FlowRelease.parse({
        ...release(),
        'draft': true,
      }, UpdateTarget.android),
      throwsFormatException,
    );
    expect(
      () => FlowRelease.parse({
        ...release(),
        'prerelease': true,
      }, UpdateTarget.android),
      throwsFormatException,
    );
  });

  test('missing digest and cross-version files never become installable', () {
    final data = release();
    final apk = (data['assets'] as List).last as Map;
    apk.remove('digest');
    expect(FlowRelease.parse(data, UpdateTarget.android).asset, isNull);
    apk['digest'] = 'sha256:${sha256.convert(image)}';
    apk['name'] = 'FlowMusic-2.9.0-19-Android.apk';
    expect(FlowRelease.parse(data, UpdateTarget.android).asset, isNull);
  });

  test(
    'an unreachable API falls back to the public release manifest',
    () async {
      final calls = <Uri>[];
      final client = MockClient((request) async {
        calls.add(request.url);
        if (request.url.host == 'api.github.com') {
          throw http.ClientException('offline');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(release())), 200);
      });
      addTearDown(client.close);
      final feed = ReleaseFeed(current: '1.7.0', target: UpdateTarget.android);
      final result = await feed.latest(client);
      expect(result?.asset?.name, endsWith('Android.apk'));
      expect(
        calls.last.toString(),
        'https://github.com/Gurara-nya/FlowMusic/releases/latest/download/FlowMusic-update.json',
      );
    },
  );

  late Directory folder;
  late ProviderContainer root;
  late List<Uri> requests;
  AppUpdateController make({
    String? digest,
    bool rateLimited = false,
    Completer<void>? delay,
  }) {
    requests = [];
    root = ProviderContainer(
      overrides: [
        releaseFeedProvider.overrideWithValue(
          ReleaseFeed(
            current: '1.9.9',
            target: UpdateTarget.android,
            temp: () async => folder,
            client: () => MockClient((req) async {
              requests.add(req.url);
              if (req.url.path.endsWith('.apk')) {
                await delay?.future;
                return http.Response.bytes(image, 200);
              }
              if (rateLimited && req.url.host == 'api.github.com') {
                return http.Response('limited', 403);
              }
              return http.Response.bytes(
                utf8.encode(jsonEncode(release(checksum: digest))),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(root.dispose);
    return root.read(appUpdateProvider.notifier);
  }

  group('download and verification', () {
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('flow-update-test-');
    });
    tearDown(() async => folder.delete(recursive: true));
    test('manual check, trusted fallback, verified file and tampering before install', () async {
      final ctrl = make(rateLimited: true);
      await ctrl.check();
      expect(requests.map((e) => e.host), ['api.github.com', 'github.com']);
      expect(root.read(appUpdateProvider).phase, UpdatePhase.available);
      expect(root.read(appUpdateProvider).release!.notes, contains('音效'));
      await ctrl.download();
      final state = root.read(appUpdateProvider);
      expect(state.phase, UpdatePhase.ready);
      expect(await state.file!.readAsBytes(), image);
      expect(state.progress, 1);
      await state.file!.writeAsString('bad');
      await ctrl.install();
      expect(root.read(appUpdateProvider).phase, UpdatePhase.failed);
      expect(root.read(appUpdateProvider).message, contains('校验'));
    });
    test(
      'the release tool generates both matching feeds from package bytes',
      () async {
        for (final suffix in ['Android.apk', 'Windows-x64.zip']) {
          await File('${folder.path}/FlowMusic-1.7.0-12-$suffix')
              .writeAsBytes(image);
        }
        final generated = await releaseManifest(folder, '1.7.0+12', '改进播放控制');
        for (final platform in [UpdateTarget.android, UpdateTarget.windows]) {
          final release = FlowRelease.parse(generated, platform);
          expect(release.version, '1.7.0');
          expect(release.notes, '改进播放控制');
          final asset = release.asset!;
          expect(asset.name, endsWith(platform.suffix));
          expect(
            await asset.verifies(File('${folder.path}/${asset.name}')),
            true,
          );
        }
      },
    );
    test('bad data never replaces a package', () async {
      final ctrl = make(digest: '0' * 64);
      await ctrl.check();
      await ctrl.download();
      expect(root.read(appUpdateProvider).phase, UpdatePhase.failed);
      expect(
        (await folder
            .list(recursive: true)
            .where((entry) => entry is File)
            .toList()),
        isEmpty,
      );
    });
    test('a cancelled download cannot publish a late response', () async {
      final release = Completer<void>();
      final ctrl = make(delay: release);
      await Future.wait([ctrl.check(), ctrl.check()]);
      expect(requests, hasLength(1));
      final future = ctrl.download();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      ctrl.cancel();
      release.complete();
      await future;
      expect(root.read(appUpdateProvider).phase, UpdatePhase.available);
      expect(
        (await folder
            .list(recursive: true)
            .where((entry) => entry is File)
            .toList()),
        isEmpty,
      );
    });
  });
}
