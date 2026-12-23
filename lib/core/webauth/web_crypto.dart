import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

/// Zero-knowledge crypto helpers shared by the embedded web server and the
/// Flutter Web client. No `dart:io` imports — runs in the browser too.
///
/// The master password never crosses the network: the browser receives the
/// vault salt, Argon2id params, wrapped DEK and `vault_kcv`, derives the KEK
/// locally, unwraps the DEK in RAM and verifies the KCV. API responses are
/// additionally encrypted with `HKDF(DEK, 'web-api-v1')` so even a corporate
/// TLS-inspecting proxy only sees ciphertext.
class WebCrypto {
  WebCrypto._();

  static final AesGcm _aes = AesGcm.with256bits();
  static final List<int> webApiAad = utf8.encode('docradar-web-api-v1');
  static const String kcvInfo = 'docradar-vault-kcv-v1';
  static const String webApiInfo = 'web-api-v1';

  static Uint8List _hmac(List<int> key, List<int> data) =>
      Uint8List.fromList(crypto.Hmac(crypto.sha256, key).convert(data).bytes);

  static String sha256Hex(List<int> data) =>
      crypto.sha256.convert(data).toString();

  static String computeKcv(Uint8List dek) {
    final bytes = _hmac(dek, utf8.encode(kcvInfo));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// RFC 5869 HKDF with a zero salt, identical to `DefaultCryptoService.hkdf`.
  static Uint8List hkdf(Uint8List ikm, String info, {int length = 32}) {
    final salt = Uint8List(32);
    final prk = _hmac(salt, ikm);
    final infoBytes = utf8.encode(info);
    final output = BytesBuilder(copy: false);
    var previous = <int>[];
    var counter = 1;
    while (output.length < length) {
      final mac = _hmac(prk, [...previous, ...infoBytes, counter]);
      previous = mac;
      output.add(mac);
      counter++;
    }
    return Uint8List.sublistView(output.takeBytes(), 0, length);
  }

  static Uint8List webApiKeyFromDek(Uint8List dek) => hkdf(dek, webApiInfo);

  static Future<Uint8List> deriveKek({
    required String password,
    required Uint8List salt,
    String algorithm = 'argon2id',
    int memoryKb = 65536,
    int iterations = 3,
    int parallelism = 2,
  }) async {
    if (algorithm.toLowerCase() == 'argon2id') {
      final argon = Argon2id(
        memory: memoryKb,
        iterations: iterations,
        parallelism: parallelism,
        hashLength: 32,
      );
      final key = await argon.deriveKey(
        secretKey: SecretKey(utf8.encode(password)),
        nonce: salt,
      );
      return Uint8List.fromList(await key.extractBytes());
    }
    throw UnsupportedError('Неподдерживаемый KDF: $algorithm');
  }

  static Future<Uint8List> unwrapDek({
    required String password,
    required Uint8List salt,
    required Map<String, dynamic> kdf,
    required Map<String, dynamic> wrappedDek,
  }) async {
    final kek = await deriveKek(
      password: password,
      salt: salt,
      algorithm: (kdf['algorithm'] ?? 'argon2id').toString(),
      memoryKb: (kdf['memory_kb'] as num?)?.toInt() ?? 65536,
      iterations: (kdf['iterations'] as num?)?.toInt() ?? 3,
      parallelism: (kdf['parallelism'] as num?)?.toInt() ?? 2,
    );
    try {
      final box = SecretBox(
        base64Decode(wrappedDek['cipher_b64'] as String),
        nonce: base64Decode(wrappedDek['nonce_b64'] as String),
        mac: Mac(base64Decode(wrappedDek['mac_b64'] as String)),
      );
      final clear = await _aes.decrypt(box, secretKey: SecretKey(kek));
      return Uint8List.fromList(clear);
    } finally {
      for (var i = 0; i < kek.length; i++) {
        kek[i] = 0;
      }
    }
  }

  /// Encrypts bytes as `nonce(12) + mac(16) + ciphertext` with the web API key.
  static Future<Uint8List> encryptBytes(Uint8List key, Uint8List plain) async {
    final nonce = _randomBytes(12);
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: webApiAad,
    );
    return Uint8List.fromList([...nonce, ...box.mac.bytes, ...box.cipherText]);
  }

  static Future<Uint8List> decryptBytes(
    Uint8List key,
    Uint8List encrypted,
  ) async {
    if (encrypted.length < 28) {
      throw const FormatException('Повреждённый шифротекст.');
    }
    final nonce = Uint8List.fromList(encrypted.sublist(0, 12));
    final mac = Mac(encrypted.sublist(12, 28));
    final cipher = encrypted.sublist(28);
    final clear = await _aes.decrypt(
      SecretBox(cipher, nonce: nonce, mac: mac),
      secretKey: SecretKey(key),
      aad: webApiAad,
    );
    return Uint8List.fromList(clear);
  }

  static Future<String> encryptJson(Uint8List key, Object value) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(value)));
    final encrypted = await encryptBytes(key, plain);
    return base64Encode(encrypted);
  }

  static Future<dynamic> decryptJson(Uint8List key, String payload) async {
    final encrypted = base64Decode(payload.trim());
    final clear = await decryptBytes(key, encrypted);
    return jsonDecode(utf8.decode(clear));
  }

  static Uint8List _randomBytes(int length) {
    final rnd = Random.secure();
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = rnd.nextInt(256);
    }
    return bytes;
  }
}
