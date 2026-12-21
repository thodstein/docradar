import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'bip39_wordlist.dart';

/// Thrown when a recovery key has invalid words, length or checksum.
class RecoveryKeyFormatException implements Exception {
  const RecoveryKeyFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Encodes 32 random bytes as a BIP-39 24-word mnemonic (256-bit entropy +
/// 8-bit checksum). 24 words are easy to write down and store in a paper safe.
String generateRecoveryWords(Uint8List entropy32) {
  if (entropy32.length != 32) {
    throw ArgumentError.value(entropy32.length, 'entropy32', 'must be 32 bytes');
  }
  final checksum = crypto.sha256.convert(entropy32).bytes[0];
  final bits = StringBuffer();
  for (final b in entropy32) {
    bits.write(b.toRadixString(2).padLeft(8, '0'));
  }
  bits.write(checksum.toRadixString(2).padLeft(8, '0').substring(0, 8));
  final bitString = bits.toString();
  final words = <String>[];
  for (var i = 0; i < 24; i++) {
    final index = int.parse(bitString.substring(i * 11, (i + 1) * 11), radix: 2);
    words.add(bip39English[index]);
  }
  return words.join(' ');
}

Uint8List randomBytes(int length) {
  final rng = Random.secure();
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = rng.nextInt(256);
  }
  return out;
}

/// Validates a 24-word recovery phrase and returns the original 32 bytes.
Uint8List recoveryWordsToEntropy(String phrase) {
  final words = phrase
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.length != 24) {
    throw RecoveryKeyFormatException(
      'Ключ восстановления должен состоять из 24 слов (сейчас ${words.length}).',
    );
  }
  final bits = StringBuffer();
  for (final word in words) {
    final index = bip39English.indexOf(word);
    if (index < 0) {
      throw RecoveryKeyFormatException('Неизвестное слово в ключе восстановления: «$word».');
    }
    bits.write(index.toRadixString(2).padLeft(11, '0'));
  }
  final bitString = bits.toString();
  final entropy = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    entropy[i] = int.parse(bitString.substring(i * 8, (i + 1) * 8), radix: 2);
  }
  final expected = crypto.sha256.convert(entropy).bytes[0];
  final actual = int.parse(bitString.substring(256, 264), radix: 2);
  if (expected != actual) {
    throw const RecoveryKeyFormatException(
      'Контрольная сумма ключа восстановления не совпадает. Проверьте порядок и написание слов.',
    );
  }
  return entropy;
}

/// Human-readable grouped form, e.g. `abandon ability ... zoo` in 4 lines of
/// 6 words for printing on the A4 recovery sheet.
String formatRecoveryKeyForPrint(String phrase) {
  final words = phrase.trim().split(RegExp(r'\s+'));
  final buffer = StringBuffer();
  for (var i = 0; i < words.length; i += 6) {
    buffer.writeln('${(i + 1).toString().padLeft(2, '0')}  ${words.sublist(i, i + 6).join('  ')}');
  }
  return buffer.toString().trimRight();
}

/// Stable fingerprint of a recovery key that is safe to show in logs/UI.
String recoveryKeyFingerprint(String phrase) {
  final digest = crypto.sha256.convert(utf8.encode(phrase.trim().toLowerCase()));
  return digest.toString().substring(0, 12).toUpperCase();
}
