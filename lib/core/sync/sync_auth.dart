import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

/// Request signing helpers shared by the LAN sync server and client.
///
/// Every authenticated request carries three headers:
///   x-docradar-device  — paired device id
///   x-docradar-ts      — UTC milliseconds (5-minute freshness window)
///   x-docradar-sig     — hex HMAC-SHA256(syncKey, deviceId\nts\nMETHOD\npath\nsha256(body))
class SyncAuth {
  const SyncAuth._();

  static String sha256Hex(List<int> data) => crypto.sha256.convert(data).toString();

  static String signingString({
    required String deviceId,
    required int tsMs,
    required String method,
    required String path,
    required List<int> body,
  }) {
    final bodyHash = sha256Hex(body);
    return '$deviceId\n$tsMs\n${method.toUpperCase()}\n$path\n$bodyHash';
  }

  static String sign({
    required List<int> syncKey,
    required String deviceId,
    required int tsMs,
    required String method,
    required String path,
    required List<int> body,
  }) {
    final message = signingString(deviceId: deviceId, tsMs: tsMs, method: method, path: path, body: body);
    return crypto.Hmac(crypto.sha256, syncKey).convert(utf8.encode(message)).toString();
  }

  static bool verify({
    required List<int> syncKey,
    required String deviceId,
    required int tsMs,
    required String method,
    required String path,
    required List<int> body,
    required String signature,
  }) {
    final expected = sign(syncKey: syncKey, deviceId: deviceId, tsMs: tsMs, method: method, path: path, body: body);
    return constantTimeEquals(expected, signature);
  }

  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static bool isFresh(int tsMs, {int windowMs = 300000, DateTime? now}) {
    final current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return (current - tsMs).abs() <= windowMs;
  }

  static String randomCode({int length = 6}) {
    final rnd = Random.secure();
    final b = StringBuffer();
    for (var i = 0; i < length; i++) {
      b.write(rnd.nextInt(10));
    }
    return b.toString();
  }
}

/// X25519 + AES-256-GCM helpers for the QR pairing handshake.
class PairCrypto {
  const PairCrypto._();
  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();

  static Uint8List hkdf(List<int> ikm, String info, {int length = 32}) {
    final salt = utf8.encode('docradar-sync-v1');
    final prk = crypto.Hmac(crypto.sha256, salt).convert(ikm).bytes;
    final out = <int>[];
    var previous = <int>[];
    var counter = 1;
    while (out.length < length) {
      final mac = crypto.Hmac(crypto.sha256, prk).convert([...previous, ...utf8.encode(info), counter]);
      previous = mac.bytes;
      out.addAll(previous);
      counter++;
    }
    return Uint8List.fromList(out.sublist(0, length));
  }

  static Future<({Uint8List seed, String publicKeyB64})> generateKeyPair() async {
    final kp = await _x25519.newKeyPair();
    final seed = await kp.extractPrivateKeyBytes();
    final pub = await kp.extractPublicKey();
    return (seed: Uint8List.fromList(seed), publicKeyB64: base64Encode(pub.bytes));
  }

  static Future<String> publicKeyFromSeed(Uint8List seed) async {
    final kp = await _x25519.newKeyPairFromSeed(seed);
    final pub = await kp.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  static Future<Uint8List> sharedKey({required Uint8List seed, required String remotePublicKeyB64}) async {
    final kp = await _x25519.newKeyPairFromSeed(seed);
    final remote = SimplePublicKey(base64Decode(remotePublicKeyB64), type: KeyPairType.x25519);
    final shared = await _x25519.sharedSecretKey(keyPair: kp, remotePublicKey: remote);
    final raw = await shared.extractBytes();
    return hkdf(raw, 'pair-x25519');
  }

  static Future<({String nonceB64, String cipherB64, String macB64})> encryptJson(
    Uint8List key,
    Map<String, dynamic> payload, {
    List<int> aad = const [],
  }) async {
    final box = await _aes.encrypt(utf8.encode(jsonEncode(payload)), secretKey: SecretKey(key), aad: aad);
    return (
      nonceB64: base64Encode(box.nonce),
      cipherB64: base64Encode(box.cipherText),
      macB64: base64Encode(box.mac.bytes),
    );
  }

  static Future<Map<String, dynamic>> decryptJson(
    Uint8List key, {
    required String nonceB64,
    required String cipherB64,
    required String macB64,
    List<int> aad = const [],
  }) async {
    final clear = await _aes.decrypt(
      SecretBox(base64Decode(cipherB64), nonce: base64Decode(nonceB64), mac: Mac(base64Decode(macB64))),
      secretKey: SecretKey(key),
      aad: aad,
    );
    return (jsonDecode(utf8.decode(clear)) as Map).cast<String, dynamic>();
  }
}
