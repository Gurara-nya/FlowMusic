import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// Pure-Dart cryptographic helpers for Ximalaya Web & Mobile protocols:
/// 1. `xm-sign` dynamic MD5 request signature
/// 2. `mobile-playpage/track/v3/baseInfo` AES-128-ECB stream URL decryption
/// 3. `mpay` `seed` LCG path de-obfuscation + RC4 `ep` token decryption
/// 4. `/nyx/v2/track/statistic/web` AES-128-ECB cloud playback progress sign
class XimalayaCrypto {
  XimalayaCrypto._();

  static final Uint8List _playUrlAesKey = _hexToBytes(
    'aaad3e4fd540b0f79dca95606e72bf93',
  );

  static final Uint8List _statisticAesKey = _hexToBytes(
    '72798eb33fd32602b6ecbd494cbe87fb',
  );

  static const String _mpayRc4Key = 'xkt3a41psizxrh9l';
  static const String _mpaySeedAlphabet =
      r'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ/\:._-1234567890';

  static final Random _random = Random.secure();

  /// Builds `xm-sign`: `md5("himalaya-<serverMs>")(<r1>)<serverMs>(<r2>)<clientMs>`.
  static String xmSign(int serverTimeMs, {int? clientTimeMs, Random? random}) {
    final rng = random ?? _random;
    final digest = md5
        .convert(utf8.encode('himalaya-$serverTimeMs'))
        .toString();
    final r1 = rng.nextInt(100);
    final r2 = rng.nextInt(100);
    final client = clientTimeMs ?? (serverTimeMs + rng.nextInt(400));
    return '$digest($r1)$serverTimeMs($r2)$client';
  }

  /// Decrypts an AES-128-ECB + PKCS7 Base64url-encoded stream URL from
  /// `mobile-playpage/track/v3/baseInfo`'s `playUrlList`.
  static String? decryptPlayUrl(String? cipherText) {
    if (cipherText == null || cipherText.trim().isEmpty) return null;
    try {
      var normalized = cipherText
          .trim()
          .replaceAll('-', '+')
          .replaceAll('_', '/')
          .replaceAll(RegExp(r'\s+'), '');
      final remainder = normalized.length % 4;
      if (remainder != 0) {
        normalized += '=' * (4 - remainder);
      }
      final encrypted = base64Decode(normalized);
      if (encrypted.isEmpty || encrypted.length % 16 != 0) return null;
      final decrypted = _aesEcbProcess(
        Uint8List.fromList(encrypted),
        _playUrlAesKey,
        encrypt: false,
      );
      var url = utf8.decode(decrypted, allowMalformed: true).trim();
      final nullIdx = url.indexOf('\u0000');
      if (nullIdx >= 0) {
        url = url.substring(0, nullIdx).trim();
      }
      if (url.startsWith('http://')) {
        url = 'https://${url.substring(7)}';
      } else if (url.startsWith('//')) {
        url = 'https:$url';
      }
      if (!url.startsWith('https://')) return null;
      return url;
    } on Object {
      return null;
    }
  }

  /// Reconstructs an obfuscated `mpay` storage path from `fileId` (`12*4*31...`)
  /// and numeric `seed`.
  static String decryptMpayFileId(String fileId, int seed) {
    var pool = _mpaySeedAlphabet;
    final table = StringBuffer();
    var state = seed.toDouble();
    final total = pool.length;
    for (var i = 0; i < total; i++) {
      state = ((211 * state + 30031) % 65536).floorToDouble();
      final index = ((state / 65536) * pool.length).floor();
      table.write(pool[index]);
      pool = pool.substring(0, index) + pool.substring(index + 1);
    }
    final mapped = table.toString();
    final path = StringBuffer();
    for (final part in fileId.split('*')) {
      final idx = int.tryParse(part.trim());
      if (idx != null && idx >= 0 && idx < mapped.length) {
        path.write(mapped[idx]);
      }
    }
    final result = path.toString();
    return result.startsWith('/') ? result : '/$result';
  }

  /// Decrypts `mpay` RC4-encrypted `ep` string into `[sign, buyKey, token, timestamp]`.
  static List<String>? decryptMpayEp(String? ep) {
    if (ep == null || ep.trim().isEmpty) return null;
    try {
      var normalized = ep.trim().replaceAll('-', '+').replaceAll('_', '/');
      final remainder = normalized.length % 4;
      if (remainder != 0) {
        normalized += '=' * (4 - remainder);
      }
      final data = base64Decode(normalized);
      final plain = _rc4(data, utf8.encode(_mpayRc4Key));
      final decoded = utf8.decode(plain, allowMalformed: true).trim();
      final parts = decoded.split('-');
      return parts.length >= 4 ? parts : null;
    } on Object {
      return null;
    }
  }

  /// Builds a playable URL from an `mpay` payload (`domain`, `fileId`, `seed`, `ep`).
  static String? buildMpayStreamUrl({
    required String domain,
    required String fileId,
    required int seed,
    required String ep,
    String apiVersion = '1.0.0',
  }) {
    final parts = decryptMpayEp(ep);
    if (parts == null || parts.length < 4) return null;
    final path = decryptMpayFileId(fileId, seed);
    var host = domain.trim();
    if (host.startsWith('http://')) {
      host = 'https://${host.substring(7)}';
    } else if (!host.startsWith('https://')) {
      host = 'https://$host';
    }
    while (host.endsWith('/')) {
      host = host.substring(0, host.length - 1);
    }
    final uri = Uri.parse('$host/download/$apiVersion$path').replace(
      queryParameters: {
        'sign': parts[0],
        'buy_key': parts[1],
        'token': parts[2],
        'timestamp': parts[3],
      },
    );
    return uri.toString();
  }

  /// Generates `sign` for `/nyx/v2/track/statistic/web` cloud listening progress sync.
  static String signTrackStatistic({
    required int trackId,
    required int startedAtMs,
    required int endedAtMs,
    required int durationSec,
    required int breakSecond,
  }) {
    final payload =
        'trackId=$trackId&startedAt=$startedAtMs&endedAt=$endedAtMs'
        '&duration=$durationSec&breakSecond=$breakSecond';
    final encrypted = _aesEcbProcess(
      Uint8List.fromList(utf8.encode(payload)),
      _statisticAesKey,
      encrypt: true,
    );
    return base64Url.encode(encrypted).replaceAll('=', '');
  }

  static Uint8List _aesEcbProcess(
    Uint8List data,
    Uint8List key, {
    required bool encrypt,
  }) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      ECBBlockCipher(AESEngine()),
    );
    cipher.init(
      encrypt,
      PaddedBlockCipherParameters<KeyParameter, Null>(KeyParameter(key), null),
    );
    return cipher.process(data);
  }

  static Uint8List _rc4(List<int> data, List<int> key) {
    final s = List<int>.generate(256, (i) => i);
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) & 0xff;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
    }
    final out = Uint8List(data.length);
    var i = 0;
    j = 0;
    for (var k = 0; k < data.length; k++) {
      i = (i + 1) & 0xff;
      j = (j + s[i]) & 0xff;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
      out[k] = data[k] ^ s[(s[i] + s[j]) & 0xff];
    }
    return out;
  }

  static Uint8List _hexToBytes(String hex) {
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
