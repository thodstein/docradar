import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Pure-Dart RFC 6238 TOTP (HMAC-SHA1, 6 digits, 30 s period) + Base32 helper.
/// Zero external dependencies; compatible with Google Authenticator, Aegis,
/// KeePassXC, Bitwarden and 1Password.
class TotpService {
  const TotpService._();

  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Generates a random Base32-encoded secret (default 160 bits / 20 bytes).
  static String generateSecret({int byteLength = 20}) {
    final rng = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(byteLength, (_) => rng.nextInt(256)),
    );
    return base32Encode(bytes);
  }

  /// Encodes raw bytes to unpadded uppercase RFC 4648 Base32.
  static String base32Encode(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | (byte & 0xff);
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        final index = (buffer >> (bitsLeft - 5)) & 0x1f;
        out.write(_base32Alphabet[index]);
        bitsLeft -= 5;
      }
    }
    if (bitsLeft > 0) {
      final index = (buffer << (5 - bitsLeft)) & 0x1f;
      out.write(_base32Alphabet[index]);
    }
    return out.toString();
  }

  /// Decodes RFC 4648 Base32 (ignores whitespace, hyphens and `=` padding).
  static Uint8List base32Decode(String input) {
    final clean = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-=]'), '');
    if (clean.isEmpty) return Uint8List(0);
    var buffer = 0;
    var bitsLeft = 0;
    final out = <int>[];
    for (var i = 0; i < clean.length; i++) {
      final ch = clean[i];
      final val = _base32Alphabet.indexOf(ch);
      if (val < 0) {
        throw FormatException('Invalid Base32 character: $ch');
      }
      buffer = (buffer << 5) | val;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        out.add((buffer >> (bitsLeft - 8)) & 0xff);
        bitsLeft -= 8;
      }
    }
    return Uint8List.fromList(out);
  }

  /// Computes the 6-digit TOTP code for a given time step counter.
  static String generateCodeForStep(
    Uint8List secretBytes,
    int counter, {
    int digits = 6,
  }) {
    final msg = ByteData(8)..setUint64(0, counter, Endian.big);
    final hmac = Hmac(sha1, secretBytes);
    final digest = hmac.convert(msg.buffer.asUint8List()).bytes;
    final offset = digest.last & 0x0f;
    final binary =
        ((digest[offset] & 0x7f) << 24) |
        ((digest[offset + 1] & 0xff) << 16) |
        ((digest[offset + 2] & 0xff) << 8) |
        (digest[offset + 3] & 0xff);
    var mod = 1;
    for (var i = 0; i < digits; i++) {
      mod *= 10;
    }
    return (binary % mod).toString().padLeft(digits, '0');
  }

  /// Generates the current TOTP code for a Base32 [base32Secret].
  static String generateCode(
    String base32Secret, {
    DateTime? now,
    int digits = 6,
    int periodSeconds = 30,
  }) {
    final key = base32Decode(base32Secret);
    if (key.isEmpty) {
      throw const FormatException('TOTP secret is empty');
    }
    final epochSeconds =
        (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
    final step = epochSeconds ~/ periodSeconds;
    return generateCodeForStep(key, step, digits: digits);
  }

  /// Verifies [code] with ±[window] step tolerance using constant-time
  /// comparison. Returns the matched time step on success (allowing replay
  /// protection), or `null` on mismatch/invalid input.
  static int? verifyCode(
    String base32Secret,
    String code, {
    DateTime? now,
    int window = 1,
    int digits = 6,
    int periodSeconds = 30,
    int? lastUsedStep,
  }) {
    final normalized = code.replaceAll(RegExp(r'\s+'), '');
    if (normalized.length != digits ||
        !RegExp(r'^\d+$').hasMatch(normalized)) {
      return null;
    }
    Uint8List key;
    try {
      key = base32Decode(base32Secret);
    } catch (_) {
      return null;
    }
    if (key.isEmpty) return null;
    final epochSeconds =
        (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
    final currentStep = epochSeconds ~/ periodSeconds;
    for (var offset = -window; offset <= window; offset++) {
      final step = currentStep + offset;
      if (step < 0) continue;
      if (lastUsedStep != null && step <= lastUsedStep) continue;
      final expected = generateCodeForStep(key, step, digits: digits);
      if (_constantTimeEquals(normalized, expected)) {
        return step;
      }
    }
    return null;
  }

  /// Builds an `otpauth://` URI suitable for QR codes in authenticator apps.
  static String buildOtpAuthUri({
    required String secret,
    String issuer = 'DocRadar',
    String account = 'WebAccess',
    int digits = 6,
    int periodSeconds = 30,
  }) {
    final cleanSecret = secret.toUpperCase().replaceAll(RegExp(r'[\s\-=]'), '');
    final label = '${Uri.encodeComponent(issuer)}:${Uri.encodeComponent(account)}';
    return 'otpauth://totp/$label?secret=$cleanSecret'
        '&issuer=${Uri.encodeQueryComponent(issuer)}'
        '&algorithm=SHA1&digits=$digits&period=$periodSeconds';
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
