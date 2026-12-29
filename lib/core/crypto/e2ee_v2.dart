import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_pkg;
import 'package:cryptography/cryptography.dart';

/// Deterministic memory scrubbing helper (Dart counterpart to Rust `zeroize`).
class Zeroize {
  const Zeroize._();

  static void bytes(Uint8List? buffer) {
    if (buffer == null) return;
    buffer.fillRange(0, buffer.length, 0);
  }

  static void list(List<int>? buffer) {
    if (buffer == null) return;
    for (var i = 0; i < buffer.length; i++) {
      buffer[i] = 0;
    }
  }
}

/// Ed25519-signed remote control command with Anti-Replay metadata (TZ v2.0 §3.2).
class SignedControlPacket {
  const SignedControlPacket({
    required this.command,
    required this.args,
    required this.seqNo,
    required this.utcTs,
    required this.signatureB64,
  });

  final String command;
  final Map<String, dynamic> args;
  final int seqNo;
  final int utcTs;
  final String signatureB64;

  String canonicalPayload() => jsonEncode({
    'command': command,
    'args': _sortedMap(args),
    'seq_no': seqNo,
    'utc_ts': utcTs,
  });

  Map<String, dynamic> toJson() => {
    'command': command,
    'args': args,
    'seq_no': seqNo,
    'utc_ts': utcTs,
    'signature_b64': signatureB64,
  };

  factory SignedControlPacket.fromJson(Map<String, dynamic> json) =>
      SignedControlPacket(
        command: (json['command'] ?? '').toString(),
        args: ((json['args'] as Map?) ?? const {}).cast<String, dynamic>(),
        seqNo: (json['seq_no'] as num?)?.toInt() ?? 0,
        utcTs: (json['utc_ts'] as num?)?.toInt() ?? 0,
        signatureB64: (json['signature_b64'] ?? '').toString(),
      );

  static Map<String, dynamic> _sortedMap(Map<String, dynamic> input) {
    final keys = input.keys.toList()..sort();
    return {for (final k in keys) k: input[k]};
  }
}

/// Verifies Ed25519 signatures, timestamp skew (±300 s), and monotonic seq_no.
class AntiReplayVerifier {
  AntiReplayVerifier({
    this.maxClockSkewSeconds = 300,
    int initialLastSeq = 0,
  }) : _lastSeenSeq = initialLastSeq;

  final int maxClockSkewSeconds;
  int _lastSeenSeq;

  int get lastSeenSeq => _lastSeenSeq;

  Future<({bool ok, String reason})> verify(
    SignedControlPacket packet, {
    required SimplePublicKey publicKey,
    DateTime? nowUtc,
  }) async {
    final nowSec = (nowUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
    if ((nowSec - packet.utcTs).abs() > maxClockSkewSeconds) {
      return (ok: false, reason: 'timestamp_skew_exceeded');
    }
    if (packet.seqNo <= _lastSeenSeq) {
      return (ok: false, reason: 'replay_detected');
    }
    try {
      final sigBytes = base64Decode(packet.signatureB64);
      if (sigBytes.length != 64) {
        return (ok: false, reason: 'invalid_signature_length');
      }
      final valid = await Ed25519().verify(
        utf8.encode(packet.canonicalPayload()),
        signature: Signature(sigBytes, publicKey: publicKey),
      );
      if (!valid) {
        return (ok: false, reason: 'bad_signature');
      }
      _lastSeenSeq = packet.seqNo;
      return (ok: true, reason: 'ok');
    } catch (_) {
      return (ok: false, reason: 'verification_error');
    }
  }
}

/// Hardened E2EE v2 crypto engine (TZ v2.0 §3):
/// - 64 KiB block padding (prevents file-size traffic analysis)
/// - Zero-metadata filename pseudonymization (`dr_<hash>.bin`)
/// - XChaCha20-Poly1305 for Telegram MTProto/E2EE bridge payloads
/// - AES-256-GCM for encrypted AI provider API keys (`K_AI_SECRETS`)
/// - Ed25519 signed remote control commands (`K_CONTROL_AUTH`)
/// - X25519 pairing keypair derivation (`K_DEVICE_PAIRING`)
class E2eeV2Engine {
  const E2eeV2Engine._();

  static const int blockSize = 65536; // 64 KiB
  static final _random = Random.secure();
  static final _xchacha = Xchacha20.poly1305Aead();
  static final _aesGcm = AesGcm.with256bits();
  static final _ed25519 = Ed25519();
  static final _x25519 = X25519();

  static Uint8List _randBytes(int len) =>
      Uint8List.fromList(List<int>.generate(len, (_) => _random.nextInt(256)));

  /// Pads [plain] with a 4-byte big-endian length prefix and random tail bytes
  /// so the result is always an exact non-zero multiple of 64 KiB.
  static Uint8List padTo64KiB(Uint8List plain) {
    final totalNeeded = 4 + plain.length;
    final rem = totalNeeded % blockSize;
    final paddedLen = rem == 0 ? totalNeeded : totalNeeded + (blockSize - rem);
    final out = Uint8List(paddedLen);
    final bd = ByteData.sublistView(out);
    bd.setUint32(0, plain.length, Endian.big);
    out.setRange(4, 4 + plain.length, plain);
    for (var i = 4 + plain.length; i < paddedLen; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  static Uint8List unpadFrom64KiB(Uint8List padded) {
    if (padded.length < 4 || padded.length % blockSize != 0) {
      throw const FormatException('Invalid 64 KiB padded block length.');
    }
    final plainLen = ByteData.sublistView(padded).getUint32(0, Endian.big);
    if (plainLen < 0 || 4 + plainLen > padded.length) {
      throw const FormatException('Corrupted padding length header.');
    }
    return Uint8List.fromList(padded.sublist(4, 4 + plainLen));
  }

  /// Masks external filenames to `dr_<24-hex>.bin` using salted SHA-256.
  static String pseudonymizeBlobName(String id, Uint8List salt) {
    final input = <int>[...utf8.encode(id), 0x3A, ...salt];
    final digest = crypto_pkg.sha256.convert(input).toString();
    return 'dr_${digest.substring(0, 24)}.bin';
  }

  /// Encrypts a Telegram bridge payload with XChaCha20-Poly1305 (24-byte nonce)
  /// after padding plaintext to an exact 64 KiB multiple.
  /// Format: `[24-byte nonce][16-byte tag][ciphertext]`.
  static Future<Uint8List> encryptTgPayload(
    Uint8List plain,
    Uint8List key32,
  ) async {
    if (key32.length != 32) {
      throw ArgumentError('K_TG_PAYLOAD must be 32 bytes.');
    }
    final padded = padTo64KiB(plain);
    final nonce = _randBytes(24);
    try {
      final box = await _xchacha.encrypt(
        padded,
        secretKey: SecretKey(key32),
        nonce: nonce,
      );
      final out = Uint8List(24 + 16 + box.cipherText.length);
      out.setRange(0, 24, nonce);
      out.setRange(24, 40, box.mac.bytes);
      out.setRange(40, out.length, box.cipherText);
      return out;
    } finally {
      Zeroize.bytes(padded);
    }
  }

  static Future<Uint8List> decryptTgPayload(
    Uint8List blob,
    Uint8List key32,
  ) async {
    if (key32.length != 32) {
      throw ArgumentError('K_TG_PAYLOAD must be 32 bytes.');
    }
    if (blob.length < 40) {
      throw const FormatException('Encrypted TG payload is too short.');
    }
    final nonce = blob.sublist(0, 24);
    final mac = Mac(blob.sublist(24, 40));
    final cipherText = blob.sublist(40);
    final padded = Uint8List.fromList(
      await _xchacha.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(key32),
      ),
    );
    try {
      return unpadFrom64KiB(padded);
    } finally {
      Zeroize.bytes(padded);
    }
  }

  /// Encrypts an AI provider secret (API key) under `K_AI_SECRETS` (AES-256-GCM).
  /// Format: `[12-byte nonce][16-byte tag][ciphertext]`.
  static Future<Uint8List> encryptAiSecret(
    String plaintext,
    Uint8List key32,
  ) async {
    if (key32.length != 32) {
      throw ArgumentError('K_AI_SECRETS must be 32 bytes.');
    }
    final plainBytes = Uint8List.fromList(utf8.encode(plaintext));
    final nonce = _randBytes(12);
    try {
      final box = await _aesGcm.encrypt(
        plainBytes,
        secretKey: SecretKey(key32),
        nonce: nonce,
      );
      final out = Uint8List(12 + 16 + box.cipherText.length);
      out.setRange(0, 12, nonce);
      out.setRange(12, 28, box.mac.bytes);
      out.setRange(28, out.length, box.cipherText);
      return out;
    } finally {
      Zeroize.bytes(plainBytes);
    }
  }

  static Future<String> decryptAiSecret(
    Uint8List cipherBlob,
    Uint8List key32,
  ) async {
    if (key32.length != 32) {
      throw ArgumentError('K_AI_SECRETS must be 32 bytes.');
    }
    if (cipherBlob.length < 28) {
      throw const FormatException('Encrypted AI secret blob is too short.');
    }
    final nonce = cipherBlob.sublist(0, 12);
    final mac = Mac(cipherBlob.sublist(12, 28));
    final cipherText = cipherBlob.sublist(28);
    final plain = Uint8List.fromList(
      await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(key32),
      ),
    );
    try {
      return utf8.decode(plain);
    } finally {
      Zeroize.bytes(plain);
    }
  }

  static Future<SimpleKeyPair> deriveControlKeyPair(Uint8List seed32) =>
      _ed25519.newKeyPairFromSeed(seed32);

  static Future<SimpleKeyPair> derivePairingKeyPair(Uint8List seed32) =>
      _x25519.newKeyPairFromSeed(seed32);

  static Future<SignedControlPacket> signControlCommand({
    required String command,
    Map<String, dynamic> args = const {},
    required int seqNo,
    required SimpleKeyPair keyPair,
    DateTime? timestampUtc,
  }) async {
    final ts =
        (timestampUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
    final unsigned = SignedControlPacket(
      command: command,
      args: args,
      seqNo: seqNo,
      utcTs: ts,
      signatureB64: '',
    );
    final sig = await _ed25519.sign(
      utf8.encode(unsigned.canonicalPayload()),
      keyPair: keyPair,
    );
    return SignedControlPacket(
      command: command,
      args: args,
      seqNo: seqNo,
      utcTs: ts,
      signatureB64: base64Encode(sig.bytes),
    );
  }
}
