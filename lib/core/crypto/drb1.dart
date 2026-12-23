import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Pure-Dart DRB1 chunk cipher shared by the VM server and the browser web
/// client. It has no `dart:io` imports so it can run under Flutter Web.
///
/// Format: `DRB1` + 12-byte base nonce, followed by chunks:
/// `uint32 big-endian length` + `ciphertext` + `16-byte GCM tag`.
/// AAD is the blob UUID; nonce for chunk N is the base nonce with the last 4
/// bytes incremented by N (byte-wise mod 256, matching DefaultCryptoService).
class Drb1ChunkCipher {
  Drb1ChunkCipher._();

  static const List<int> magic = [0x44, 0x52, 0x42, 0x31]; // DRB1
  static const int headerLength = 16;
  static const int defaultChunkSize = 64 * 1024;
  static final AesGcm _aes = AesGcm.with256bits();

  static bool looksLikeDrb1(List<int> bytes) =>
      bytes.length >= headerLength &&
      bytes[0] == magic[0] &&
      bytes[1] == magic[1] &&
      bytes[2] == magic[2] &&
      bytes[3] == magic[3];

  static Uint8List nonceFor(Uint8List baseNonce, int counter) {
    final nonce = Uint8List.fromList(baseNonce);
    final c = counter & 0xFFFFFFFF;
    nonce[8] = (nonce[8] + ((c >> 24) & 0xFF)) & 0xFF;
    nonce[9] = (nonce[9] + ((c >> 16) & 0xFF)) & 0xFF;
    nonce[10] = (nonce[10] + ((c >> 8) & 0xFF)) & 0xFF;
    nonce[11] = (nonce[11] + (c & 0xFF)) & 0xFF;
    return nonce;
  }

  static Uint8List randomNonce() {
    final rnd = Random.secure();
    final nonce = Uint8List(12);
    for (var i = 0; i < nonce.length; i++) {
      nonce[i] = rnd.nextInt(256);
    }
    return nonce;
  }

  /// Decrypts a DRB1 blob in memory. Throws [FormatException] on malformed
  /// structure and [SecretBoxAuthenticationError] on a wrong key/tampering.
  static Future<Uint8List> decrypt(
    Uint8List encrypted,
    Uint8List key,
    String blobUuid, {
    int chunkSize = defaultChunkSize,
  }) async {
    if (!looksLikeDrb1(encrypted)) {
      throw const FormatException('Неизвестный формат зашифрованного файла.');
    }
    final baseNonce = Uint8List.fromList(encrypted.sublist(4, 16));
    final aad = utf8.encode(blobUuid);
    final out = BytesBuilder(copy: false);
    var offset = headerLength;
    var counter = 0;
    while (offset < encrypted.length) {
      if (offset + 4 > encrypted.length) {
        throw const FormatException(
          'Повреждённая структура зашифрованного файла.',
        );
      }
      final len = ByteData.sublistView(
        encrypted,
        offset,
        offset + 4,
      ).getUint32(0, Endian.big);
      offset += 4;
      if (len < 16 || len > chunkSize + 16) {
        throw const FormatException(
          'Некорректный размер чанка зашифрованного файла.',
        );
      }
      if (offset + len > encrypted.length) {
        throw const FormatException('Файл обрезан: не хватает данных чанка.');
      }
      final cipherText = Uint8List.sublistView(
        encrypted,
        offset,
        offset + len - 16,
      );
      final mac = Mac(
        Uint8List.sublistView(encrypted, offset + len - 16, offset + len),
      );
      offset += len;
      final clear = await _aes.decrypt(
        SecretBox(cipherText, nonce: nonceFor(baseNonce, counter), mac: mac),
        secretKey: SecretKey(key),
        aad: aad,
      );
      out.add(clear);
      counter++;
    }
    return out.takeBytes();
  }

  /// Encrypts bytes into the DRB1 format. Optionally reuses [baseNonce] for
  /// deterministic tests; production always uses a fresh random nonce.
  static Future<({Uint8List bytes, Uint8List baseNonce})> encrypt(
    Uint8List plain,
    Uint8List key,
    String blobUuid, {
    Uint8List? baseNonce,
    int chunkSize = defaultChunkSize,
  }) async {
    final nonce = baseNonce == null
        ? randomNonce()
        : Uint8List.fromList(baseNonce);
    if (nonce.length != 12) {
      throw ArgumentError.value(nonce.length, 'baseNonce', 'must be 12 bytes');
    }
    final aad = utf8.encode(blobUuid);
    final out = BytesBuilder(copy: false);
    out.add(magic);
    out.add(nonce);
    var offset = 0;
    var counter = 0;
    while (offset < plain.length) {
      final end = (offset + chunkSize < plain.length)
          ? offset + chunkSize
          : plain.length;
      final chunk = Uint8List.sublistView(plain, offset, end);
      final box = await _aes.encrypt(
        chunk,
        secretKey: SecretKey(key),
        nonce: nonceFor(nonce, counter),
        aad: aad,
      );
      final payload = BytesBuilder(copy: false)
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      final payloadBytes = payload.takeBytes();
      final lenBytes = ByteData(4)
        ..setUint32(0, payloadBytes.length, Endian.big);
      out.add(lenBytes.buffer.asUint8List());
      out.add(payloadBytes);
      offset = end;
      counter++;
    }
    return (bytes: out.takeBytes(), baseNonce: nonce);
  }
}
