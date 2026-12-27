import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flowmusic/core/update/update_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  final official = Uri.parse(
    'https://api.github.com/repos/Gurara-nya/FlowMusic/releases/latest',
  );
  test('the Android 7 trust anchor is the public ISRG Root X1', () {
    final file = File('android/app/src/main/res/raw/flow_isrg_root_x1.pem');
    final text = file.readAsStringSync();
    final lines = const LineSplitter().convert(text);
    expect(lines.first, '-----BEGIN CERTIFICATE-----');
    expect(lines.last, '-----END CERTIFICATE-----');
    final bytes = base64.decode(lines.sublist(1, lines.length - 1).join());
    expect(
      sha256.convert(bytes).toString(),
      '96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6',
    );
    final context = SecurityContext(withTrustedRoots: true);
    expect(
      () => context.setTrustedCertificatesBytes(file.readAsBytesSync()),
      returnsNormally,
    );
  });
  test(
    'the update client never opens an unrelated or non-HTTPS site',
    () async {
      var opened = 0;
      final transport = AndroidUpdateClient(
        root: () async {
          opened++;
          return null;
        },
      );
      addTearDown(transport.close);
      for (final url in [
        official.replace(scheme: 'http'),
        official.replace(host: 'api.github.com.invalid'),
        official.replace(userInfo: 'user'),
        official.replace(port: 8080),
        Uri.https('www.ximalaya.com', '/'),
      ]) {
        await expectLater(
          transport.get(url),
          throwsA(isA<http.ClientException>()),
        );
      }
      await expectLater(
        transport.post(official),
        throwsA(isA<http.ClientException>()),
      );
      expect(opened, 0);
    },
  );
  test(
    'cancel while awaiting the platform response cannot start a request',
    () async {
      final root = Completer<Uint8List?>();
      final client = AndroidUpdateClient(root: () => root.future);
      final result = client.send(http.Request('GET', official));
      client.close();
      root.complete(null);
      await expectLater(result, throwsA(isA<http.ClientException>()));
      await expectLater(
        client.get(official),
        throwsA(isA<http.ClientException>()),
      );
    },
  );
}
