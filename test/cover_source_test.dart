import 'dart:async';
import 'dart:io';

import 'package:flowmusic/core/models/music_models.dart';
import 'package:flowmusic/core/player/system_artwork.dart';
import 'package:flowmusic/design_system/cover_source.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

const song = Track(
  id: 7,
  name: '本地测试',
  artists: [],
  album: AlbumRef(id: 1, name: '封面', coverUrl: 'https://covers.invalid/test'),
  durationMs: 3500,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('flow-cover-test-');
  });
  tearDown(() async {
    await sandbox.delete(recursive: true);
  });
  for (final ext in ['png', 'jpg']) {
    test('the UI and media service share one full resolution $ext', () async {
      final source = img.Image(width: 512, height: 512);
      source.setPixelRgb(10, 82, 15, 122, 200);
      final bytes = ext == 'jpg'
          ? img.encodeJpg(source)
          : img.encodePng(source);
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        return http.Response.bytes(bytes, 200);
      });
      final covers = CoverSource(client: client);
      final media = SystemArtwork(
        source: covers,
        temporaryDirectory: () async => sandbox,
      );
      final frame = Completer<ImageInfo>();
      final key = song.resizedCover(512)!;
      final provider = CoverImage(key, source: covers);
      final stream = provider.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((info, _) => frame.complete(info));
      stream.addListener(listener);
      final file = media.resolve(song);
      final both = await Future.wait([file, media.resolve(song)]);
      final info = await frame.future;
      expect(info.image.width, 512);
      expect(info.image.height, 512);
      stream.removeListener(listener);
      info.dispose();
      await provider.evict();
      expect(requests, 1);
      expect(both.first, both.last);
      final local = File.fromUri(both.first!);
      expect(local.path, endsWith('.$ext'));
      expect(await local.readAsBytes(), bytes);
      covers.clear();
      expect(
        await media.resolve(song),
        both.first,
        reason: 'disk remains usable offline',
      );
      expect(requests, 1);
      expect(await local.parent.list().length, 1);
    });
  }

  test(
    'only the system copy of a large image is resized and keeps its aspect',
    () async {
      final bytes = img.encodePng(
        img.Image(width: 1280, height: 720, numChannels: 4),
      );
      final source = CoverSource(
        client: MockClient((_) async => http.Response.bytes(bytes, 200)),
      );
      final media = SystemArtwork(
        source: source,
        temporaryDirectory: () async => sandbox,
      );
      final uri = await media.resolve(song);
      final copy = img.decodeImage(await File.fromUri(uri!).readAsBytes())!;
      expect((copy.width, copy.height), (512, 288));
      expect(await source.bytes(song.resizedCover(512)!), bytes);
    },
  );

  test(
    'a failed fetch can retry and encoded images are bounded by bytes',
    () async {
      var n = 0;
      final bytes = img.encodePng(img.Image(width: 21, height: 14));
      final source = CoverSource(
        byteBudget: bytes.length,
        client: MockClient((_) async {
          n++;
          if (n == 1) return http.Response('offline', 503);
          return http.Response.bytes(bytes, 200);
        }),
      );
      const first = 'https://covers.invalid/first';
      await expectLater(
        source.bytes(first),
        throwsA(isA<NetworkImageLoadException>()),
      );
      await source.bytes(first);
      await source.bytes(first);
      expect(n, 2);
      await source.bytes('https://covers.invalid/second');
      await source.bytes(first);
      expect(n, 4);
    },
  );
}
