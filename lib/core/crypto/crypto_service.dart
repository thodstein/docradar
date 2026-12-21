import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import 'recovery_key.dart';

class CryptoException implements Exception {
  const CryptoException(this.message);
  final String message;
  @override
  String toString() => message;
}

class KdfParams {
  const KdfParams({
    this.algorithm = 'argon2id',
    this.memoryKb = 65536,
    this.iterations = 3,
    this.parallelism = 2,
  });

  final String algorithm;
  final int memoryKb;
  final int iterations;
  final int parallelism;

  Map<String, dynamic> toJson() => {
        'algorithm': algorithm,
        'memory_kb': memoryKb,
        'iterations': iterations,
        'parallelism': parallelism,
      };

  factory KdfParams.fromJson(Map<String, dynamic> json) => KdfParams(
        algorithm: (json['algorithm'] ?? 'argon2id').toString(),
        memoryKb: (json['memory_kb'] as num?)?.toInt() ?? 65536,
        iterations: (json['iterations'] as num?)?.toInt() ?? 3,
        parallelism: (json['parallelism'] as num?)?.toInt() ?? 2,
      );

  static const production = KdfParams();

  /// Fast parameters for unit tests and low-power smoke checks only.
  static const fast = KdfParams(memoryKb: 256, iterations: 1, parallelism: 1);
}

/// JSON-serializable AES-GCM wrapped key blob.
class WrappedKey {
  const WrappedKey({
    required this.nonceB64,
    required this.cipherB64,
    required this.macB64,
  });

  final String nonceB64;
  final String cipherB64;
  final String macB64;

  Map<String, dynamic> toJson() => {
        'nonce_b64': nonceB64,
        'cipher_b64': cipherB64,
        'mac_b64': macB64,
      };

  factory WrappedKey.fromJson(Map<String, dynamic> json) => WrappedKey(
        nonceB64: json['nonce_b64'] as String,
        cipherB64: json['cipher_b64'] as String,
        macB64: json['mac_b64'] as String,
      );
}

/// Result of a streaming blob encryption.
class EncryptedBlobResult {
  const EncryptedBlobResult({
    required this.nonceB64,
    required this.plainSha256,
    required this.encryptedBytes,
    required this.plainBytes,
  });

  /// Base 12-byte nonce of the chunk chain (also stored inside the header).
  final String nonceB64;
  final String plainSha256;
  final int encryptedBytes;
  final int plainBytes;
}

/// Abstract cryptography contract from section 11 of the specification.
/// The production implementation uses Argon2id + AES-256-GCM + HMAC-SHA256.
abstract interface class CryptoService {
  Future<Uint8List> deriveKek(String password, Uint8List salt, {KdfParams? params});

  Future<WrappedKey> wrapKey(Uint8List keyToWrap, Uint8List wrappingKey, {List<int>? aad});

  Future<Uint8List> unwrapKey(WrappedKey wrapped, Uint8List wrappingKey, {List<int>? aad});

  Future<Uint8List> encryptBytes(Uint8List plain, Uint8List key, {List<int>? aad});

  Future<Uint8List> decryptBytes(Uint8List encrypted, Uint8List key, {List<int>? aad});

  /// Chunked AES-256-GCM stream (64 KiB chunks, unique base nonce, counter per
  /// chunk, blob UUID as AAD). Writes header + chunks into [output] and
  /// returns the base nonce.
  Future<Uint8List> encryptStream(
    Stream<List<int>> input,
    IOSink output,
    Uint8List key,
    String blobUuid, {
    Uint8List? baseNonce,
  });

  /// Decrypts a chunked blob stream and verifies structure and AEAD tags.
  Stream<List<int>> decryptStream(
    Stream<List<int>> input,
    Uint8List key,
    String blobUuid,
  );

  String generateRecoveryKey();

  Future<WrappedKey> wrapDekWithRecoveryKey(Uint8List dek, String recoveryKey);

  Future<Uint8List> unwrapDekWithRecoveryKey(WrappedKey wrapped, String recoveryKey);

  String computeKcv(Uint8List dek);

  String computeSha256(List<int> data);

  Uint8List hkdf(Uint8List ikm, String info, {int length = 32});
}

class DefaultCryptoService implements CryptoService {
  DefaultCryptoService({this.chunkSize = 64 * 1024});

  static const _magic = 'DRB1';
  static const _headerLength = 16; // 4-byte magic + 12-byte base nonce
  final int chunkSize;

  final AesGcm _aes = AesGcm.with256bits();

  static List<int> _hmacSha256(List<int> key, List<int> data) =>
      crypto.Hmac(crypto.sha256, key).convert(data).bytes;

  @override
  Future<Uint8List> deriveKek(String password, Uint8List salt, {KdfParams? params}) async {
    final p = params ?? KdfParams.production;
    final argon = Argon2id(
      memory: p.memoryKb,
      iterations: p.iterations,
      parallelism: p.parallelism,
      hashLength: 32,
    );
    final key = await argon.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  @override
  Future<WrappedKey> wrapKey(Uint8List keyToWrap, Uint8List wrappingKey, {List<int>? aad}) async {
    final nonce = randomBytes(12);
    final box = await _aes.encrypt(
      keyToWrap,
      secretKey: SecretKey(wrappingKey),
      nonce: nonce,
      aad: aad ?? const [],
    );
    return WrappedKey(
      nonceB64: base64Encode(box.nonce),
      cipherB64: base64Encode(box.cipherText),
      macB64: base64Encode(box.mac.bytes),
    );
  }

  @override
  Future<Uint8List> unwrapKey(WrappedKey wrapped, Uint8List wrappingKey, {List<int>? aad}) async {
    try {
      final box = SecretBox(
        base64Decode(wrapped.cipherB64),
        nonce: Uint8List.fromList(base64Decode(wrapped.nonceB64)),
        mac: Mac(base64Decode(wrapped.macB64)),
      );
      final clear = await _aes.decrypt(box, secretKey: SecretKey(wrappingKey), aad: aad ?? const []);
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const CryptoException('Неверный ключ или повреждённые данные.');
    }
  }

  @override
  Future<Uint8List> encryptBytes(Uint8List plain, Uint8List key, {List<int>? aad}) async {
    final nonce = randomBytes(12);
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: aad ?? const [],
    );
    return Uint8List.fromList([...nonce, ...box.mac.bytes, ...box.cipherText]);
  }

  @override
  Future<Uint8List> decryptBytes(Uint8List encrypted, Uint8List key, {List<int>? aad}) async {
    if (encrypted.length < 28) {
      throw const CryptoException('Повреждённый шифротекст.');
    }
    try {
      final nonce = Uint8List.fromList(encrypted.sublist(0, 12));
      final mac = Mac(encrypted.sublist(12, 28));
      final cipherText = encrypted.sublist(28);
      final clear = await _aes.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(key),
        aad: aad ?? const [],
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const CryptoException('Не удалось расшифровать данные: ключ неверен или файл повреждён.');
    }
  }

  Uint8List _nonceFor(Uint8List baseNonce, int counter) {
    final nonce = Uint8List.fromList(baseNonce);
    // Last 4 bytes form a big-endian chunk counter; overflow wraps (2^32
    // chunks * 64 KiB = 256 TiB, far beyond any realistic single blob).
    final c = counter & 0xFFFFFFFF;
    nonce[8] = (nonce[8] + ((c >> 24) & 0xFF)) & 0xFF;
    nonce[9] = (nonce[9] + ((c >> 16) & 0xFF)) & 0xFF;
    nonce[10] = (nonce[10] + ((c >> 8) & 0xFF)) & 0xFF;
    nonce[11] = (nonce[11] + (c & 0xFF)) & 0xFF;
    return nonce;
  }

  Future<void> _writeChunk(
    IOSink output,
    List<int> plain,
    Uint8List key,
    Uint8List aad,
    Uint8List baseNonce,
    int counter,
  ) async {
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: _nonceFor(baseNonce, counter),
      aad: aad,
    );
    final payload = Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
    final len = ByteData(4)..setUint32(0, payload.length, Endian.big);
    output.add(len.buffer.asUint8List());
    output.add(payload);
  }

  @override
  Future<Uint8List> encryptStream(
    Stream<List<int>> input,
    IOSink output,
    Uint8List key,
    String blobUuid, {
    Uint8List? baseNonce,
  }) async {
    final nonceBase = baseNonce ?? randomBytes(12);
    final aad = Uint8List.fromList(utf8.encode(blobUuid));
    output.add([...ascii.encode(_magic), ...nonceBase]);
    final buffer = BytesBuilder(copy: false);
    var counter = 0;
    await for (final part in input) {
      buffer.add(part);
      while (buffer.length >= chunkSize) {
        final all = buffer.takeBytes();
        final chunk = Uint8List.sublistView(all, 0, chunkSize);
        final rest = all.sublist(chunkSize);
        if (rest.isNotEmpty) buffer.add(rest);
        await _writeChunk(output, chunk, key, aad, nonceBase, counter++);
      }
    }
    final tail = buffer.takeBytes();
    if (tail.isNotEmpty) {
      await _writeChunk(output, tail, key, aad, nonceBase, counter++);
    }
    await output.flush();
    return nonceBase;
  }

  @override
  Stream<List<int>> decryptStream(Stream<List<int>> input, Uint8List key, String blobUuid) async* {
    final aad = Uint8List.fromList(utf8.encode(blobUuid));
    final iterator = StreamIterator<List<int>>(input);
    final pending = BytesBuilder(copy: false);

    Future<bool> pump(int need) async {
      while (pending.length < need) {
        if (!await iterator.moveNext()) break;
        pending.add(iterator.current);
      }
      return pending.length >= need;
    }

    Uint8List take(int n) {
      final all = pending.takeBytes();
      final head = Uint8List.sublistView(all, 0, n);
      if (all.length > n) pending.add(all.sublist(n));
      return head;
    }

    try {
      if (!await pump(_headerLength)) {
        throw const CryptoException('Файл хранилища слишком короткий.');
      }
      final header = take(_headerLength);
      final magic = ascii.decode(header.sublist(0, 4), allowInvalid: true);
      if (magic != _magic) {
        throw const CryptoException('Неизвестный формат зашифрованного файла.');
      }
      final baseNonce = Uint8List.fromList(header.sublist(4, 16));
      var counter = 0;
      while (true) {
        // Try to read a 4-byte chunk length.
        if (!await pump(4)) {
          if (pending.length == 0) break;
          throw const CryptoException('Повреждённая структура зашифрованного файла.');
        }
        final lenBytes = take(4);
        final len = ByteData.sublistView(lenBytes).getUint32(0, Endian.big);
        if (len < 16 || len > chunkSize + 16) {
          throw const CryptoException('Некорректный размер чанка зашифрованного файла.');
        }
        if (!await pump(len)) {
          throw const CryptoException('Файл обрезан: не хватает данных чанка.');
        }
        final payload = take(len);
        final cipherText = payload.sublist(0, payload.length - 16);
        final mac = Mac(payload.sublist(payload.length - 16));
        try {
          final clear = await _aes.decrypt(
            SecretBox(cipherText, nonce: _nonceFor(baseNonce, counter), mac: mac),
            secretKey: SecretKey(key),
            aad: aad,
          );
          yield clear;
        } on SecretBoxAuthenticationError {
          throw const CryptoException(
            'Проверка целостности не пройдена: файл повреждён или изменён.',
          );
        }
        counter++;
      }
    } finally {
      await iterator.cancel();
    }
  }

  @override
  String generateRecoveryKey() => generateRecoveryWords(randomBytes(32));

  Uint8List _recoveryWrapKey(String recoveryKey) {
    final entropy = recoveryWordsToEntropy(recoveryKey);
    return hkdf(entropy, 'docradar-recovery-wrap-v1');
  }

  @override
  Future<WrappedKey> wrapDekWithRecoveryKey(Uint8List dek, String recoveryKey) =>
      wrapKey(dek, _recoveryWrapKey(recoveryKey));

  @override
  Future<Uint8List> unwrapDekWithRecoveryKey(WrappedKey wrapped, String recoveryKey) =>
      unwrapKey(wrapped, _recoveryWrapKey(recoveryKey));

  @override
  String computeKcv(Uint8List dek) {
    final bytes = _hmacSha256(dek, utf8.encode('docradar-vault-kcv-v1'));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  @override
  String computeSha256(List<int> data) => crypto.sha256.convert(data).toString();

  @override
  Uint8List hkdf(Uint8List ikm, String info, {int length = 32}) {
    // RFC 5869 extract-then-expand with an empty salt.
    final salt = Uint8List(32);
    final prk = _hmacSha256(salt, ikm);
    final infoBytes = utf8.encode(info);
    final output = BytesBuilder(copy: false);
    var previous = <int>[];
    var counter = 1;
    while (output.length < length) {
      final mac = _hmacSha256(
        prk,
        [...previous, ...infoBytes, counter],
      );
      previous = mac;
      output.add(previous);
      counter++;
    }
    return Uint8List.sublistView(output.takeBytes(), 0, length);
  }

  /// Convenience helper used by BlobStore to encrypt a whole file.
  Future<EncryptedBlobResult> encryptFile(File source, File target, Uint8List key, String blobUuid) async {
    final plainHash = await sha256File(source);
    target.parent.createSync(recursive: true);
    final sink = target.openWrite();
    Uint8List nonce;
    try {
      nonce = await encryptStream(source.openRead(), sink, key, blobUuid);
    } finally {
      await sink.flush();
      await sink.close();
    }
    return EncryptedBlobResult(
      nonceB64: base64Encode(nonce),
      plainSha256: plainHash,
      encryptedBytes: await target.length(),
      plainBytes: await source.length(),
    );
  }

  /// Decrypts [source] into [target], returning the SHA-256 of decrypted data.
  Future<String> decryptFile(File source, File target, Uint8List key, String blobUuid) async {
    target.parent.createSync(recursive: true);
    final sink = target.openWrite();
    final hashSink = _DigestSink();
    try {
      await for (final chunk in decryptStream(source.openRead(), key, blobUuid)) {
        hashSink.add(chunk);
        sink.add(chunk);
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    return hashSink.digest.toString();
  }
}

Future<String> sha256File(File file) async {
  final sink = _DigestSink();
  await for (final chunk in file.openRead()) {
    sink.add(chunk);
  }
  return sink.digest.toString();
}

class _DigestSink implements Sink<List<int>> {
  final _builder = BytesBuilder(copy: false);
  @override
  void add(List<int> data) => _builder.add(data);
  @override
  void close() {}
  crypto.Digest get digest => crypto.sha256.convert(_builder.takeBytes());
}
