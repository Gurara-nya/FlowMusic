import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// Pure-Dart cryptographic implementation for NetEase Cloud Music's
/// `weapi` (double AES-128-CBC + RSA-1024) and `eapi` (MD5 + AES-128-ECB).
/// Zero Node.js or native FFI required — runs identically on Android, Windows,
/// and macOS.
class NeteaseCrypto {
  NeteaseCrypto._();

  static const String _base62 =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  static final Uint8List _presetKey = Uint8List.fromList(
    utf8.encode('0CoJUm6Qyw8W8jud'),
  );
  static final Uint8List _iv = Uint8List.fromList(
    utf8.encode('0102030405060708'),
  );
  static final Uint8List _eapiKey = Uint8List.fromList(
    utf8.encode('e82ckenh8dichen8'),
  );

  static final BigInt _rsaExponent = BigInt.from(0x10001);
  static final BigInt _rsaModulus = BigInt.parse(
    '00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7'
    'b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280'
    '104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932'
    '575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b'
    '3ece0462db0a22b8e7',
    radix: 16,
  );

  static final Random _random = Random.secure();

  /// Encrypts a JSON-serializable map using NetEase `weapi`.
  /// Returns form fields `{'params': ..., 'encSecKey': ...}`.
  static Map<String, String> weapi(Map<String, dynamic> object) {
    final text = jsonEncode(object);
    final secretChars = List<String>.generate(
      16,
      (_) => _base62[_random.nextInt(_base62.length)],
    );
    final secretKeyStr = secretChars.join();
    final secretKeyBytes = Uint8List.fromList(utf8.encode(secretKeyStr));

    // Pass 1: AES-128-CBC with presetKey -> Base64 string
    final firstPass = base64Encode(
      _aesCbcEncrypt(Uint8List.fromList(utf8.encode(text)), _presetKey, _iv),
    );

    // Pass 2: AES-128-CBC on the UTF-8 bytes of firstPass Base64 string -> Base64
    final params = base64Encode(
      _aesCbcEncrypt(
        Uint8List.fromList(utf8.encode(firstPass)),
        secretKeyBytes,
        _iv,
      ),
    );

    // RSA no-padding modular exponentiation on reversed secretKey
    final reversedKey = secretChars.reversed.join();
    final reversedBytes = utf8.encode(reversedKey);
    BigInt messageInt = BigInt.zero;
    for (final b in reversedBytes) {
      messageInt = (messageInt << 8) | BigInt.from(b & 0xff);
    }
    final encryptedInt = messageInt.modPow(_rsaExponent, _rsaModulus);
    final encSecKey = encryptedInt.toRadixString(16).padLeft(256, '0');

    return {'params': params, 'encSecKey': encSecKey};
  }

  /// Encrypts a JSON-serializable map for [apiUrl] (e.g. `/api/song/lyric/v1`)
  /// using NetEase `eapi`. Returns form field `{'params': UPPER_HEX}`.
  static Map<String, String> eapi(String apiUrl, Map<String, dynamic> object) {
    final text = jsonEncode(object);
    final message = 'nobody${apiUrl}use${text}md5forencrypt';
    final digest = md5.convert(utf8.encode(message)).toString();
    final payload = '$apiUrl-36cd479b6b5-$text-36cd479b6b5-$digest';
    final encrypted = _aesEcbEncrypt(
      Uint8List.fromList(utf8.encode(payload)),
      _eapiKey,
    );
    return {'params': _bytesToUpperHex(encrypted)};
  }

  static Uint8List _aesCbcEncrypt(
    Uint8List data,
    Uint8List key,
    Uint8List iv,
  ) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    );
    cipher.init(
      true,
      PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
        ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
        null,
      ),
    );
    return cipher.process(data);
  }

  static Uint8List _aesEcbEncrypt(Uint8List data, Uint8List key) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      ECBBlockCipher(AESEngine()),
    );
    cipher.init(
      true,
      PaddedBlockCipherParameters<KeyParameter, Null>(
        KeyParameter(key),
        null,
      ),
    );
    return cipher.process(data);
  }

  static String _bytesToUpperHex(Uint8List bytes) {
    const hexChars = '0123456789ABCDEF';
    final out = StringBuffer();
    for (final b in bytes) {
      out.write(hexChars[(b >> 4) & 0x0f]);
      out.write(hexChars[b & 0x0f]);
    }
    return out.toString();
  }
}
