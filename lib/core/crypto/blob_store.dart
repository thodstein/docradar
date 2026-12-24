import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../utils/safe_log.dart';
import 'crypto_service.dart';

class StoredBlob {
  const StoredBlob({
    required this.blobUuid,
    required this.nonceB64,
    required this.sha256,
    required this.sizeBytes,
    required this.plainBytes,
  });

  final String blobUuid;
  final String nonceB64;
  final String sha256;
  final int sizeBytes;
  final int plainBytes;
}

class BlobIntegrityException implements Exception {
  const BlobIntegrityException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _EncryptRequest {
  const _EncryptRequest(
    this.sourcePath,
    this.targetPath,
    this.dek,
    this.blobUuid,
  );
  final String sourcePath;
  final String targetPath;
  final Uint8List dek;
  final String blobUuid;
}

Future<EncryptedBlobResult> _encryptIsolate(_EncryptRequest r) {
  final service = DefaultCryptoService();
  return service.encryptFile(
    File(r.sourcePath),
    File(r.targetPath),
    r.dek,
    r.blobUuid,
  );
}

class _DecryptRequest {
  const _DecryptRequest(
    this.sourcePath,
    this.targetPath,
    this.dek,
    this.blobUuid,
  );
  final String sourcePath;
  final String targetPath;
  final Uint8List dek;
  final String blobUuid;
}

Future<String> _decryptIsolate(_DecryptRequest r) {
  final service = DefaultCryptoService();
  return service.decryptFile(
    File(r.sourcePath),
    File(r.targetPath),
    r.dek,
    r.blobUuid,
  );
}

/// Manages encrypted attachment blobs in `vault/blobs/<uuid>.enc` and
/// guarantees that decrypted files only live inside the isolated temp folder.
class BlobStore {
  BlobStore({
    required this.blobsDir,
    required this.tempDir,
    CryptoService? crypto,
    Uuid? uuid,
  }) : crypto = crypto ?? DefaultCryptoService(),
       _uuid = uuid ?? const Uuid();

  final Directory blobsDir;
  final Directory tempDir;
  final CryptoService crypto;
  final Uuid _uuid;

  /// Strict blob identifier validation: ids come from local UUIDs or sync
  /// payloads, so path separators and traversal sequences are rejected before
  /// touching the filesystem.
  static final RegExp _blobIdPattern = RegExp(r'^[A-Za-z0-9_-]{4,100}$');

  bool isValidBlobId(String blobUuid) => _blobIdPattern.hasMatch(blobUuid);

  File blobFile(String blobUuid) {
    if (!isValidBlobId(blobUuid)) {
      throw FormatException('Некорректный идентификатор блоба: $blobUuid');
    }
    return File(p.join(blobsDir.path, '$blobUuid.enc'));
  }

  bool exists(String blobUuid) =>
      isValidBlobId(blobUuid) && blobFile(blobUuid).existsSync();

  /// Encrypts a whole file in a background isolate (streaming, 64 KiB chunks).
  Future<StoredBlob> encryptFile(
    File source,
    Uint8List dek, {
    String? blobUuid,
  }) async {
    final id = blobUuid ?? _uuid.v4();
    blobsDir.createSync(recursive: true);
    final target = blobFile(id);
    final part = File('${target.path}.part');
    if (part.existsSync()) part.deleteSync();
    try {
      final result = await Isolate.run(
        () => _encryptIsolate(
          _EncryptRequest(source.path, part.path, Uint8List.fromList(dek), id),
        ),
      );
      if (target.existsSync()) target.deleteSync();
      await part.rename(target.path);
      return StoredBlob(
        blobUuid: id,
        nonceB64: result.nonceB64,
        sha256: result.plainSha256,
        sizeBytes: result.encryptedBytes,
        plainBytes: result.plainBytes,
      );
    } catch (_) {
      if (part.existsSync()) {
        try {
          part.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Encrypts an in-memory byte buffer (e.g. a preview thumbnail) into a blob.
  Future<StoredBlob> encryptBytes(
    Uint8List bytes,
    Uint8List dek, {
    String? blobUuid,
  }) async {
    tempDir.createSync(recursive: true);
    final tmp = File(p.join(tempDir.path, 'mem_${_uuid.v4()}.bin'));
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      return await encryptFile(tmp, dek, blobUuid: blobUuid);
    } finally {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
    }
  }

  /// Decrypts a blob into an isolated temp folder. Caller MUST delete the
  /// returned file in `finally` (or call [cleanupTemp]).
  Future<File> decryptToTemp(
    String blobUuid,
    Uint8List dek, {
    String filename = 'document.bin',
    String? expectedSha256,
  }) async {
    final source = blobFile(blobUuid);
    if (!source.existsSync()) {
      throw BlobIntegrityException(
        'Зашифрованный файл вложения не найден локально.',
      );
    }
    final safeName = filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final dir = Directory(p.join(tempDir.path, 'view_${_uuid.v4()}'));
    dir.createSync(recursive: true);
    final target = File(
      p.join(dir.path, safeName.isEmpty ? 'document.bin' : safeName),
    );
    try {
      final sha = await Isolate.run(
        () => _decryptIsolate(
          _DecryptRequest(
            source.path,
            target.path,
            Uint8List.fromList(dek),
            blobUuid,
          ),
        ),
      );
      if (expectedSha256 != null &&
          expectedSha256.isNotEmpty &&
          sha != expectedSha256) {
        throw const BlobIntegrityException(
          'SHA-256 расшифрованного файла не совпадает с ожидаемым.',
        );
      }
      return target;
    } catch (_) {
      if (target.existsSync()) target.deleteSync();
      rethrow;
    }
  }

  /// Decrypts directly to bytes, e.g. for preview widgets. Never persist them.
  Future<Uint8List> decryptBytes(
    String blobUuid,
    Uint8List dek, {
    String? expectedSha256,
  }) async {
    final source = blobFile(blobUuid);
    if (!source.existsSync()) {
      throw BlobIntegrityException(
        'Зашифрованный файл вложения не найден локально.',
      );
    }
    final bytes = <int>[];
    await for (final chunk in crypto.decryptStream(
      source.openRead(),
      dek,
      blobUuid,
    )) {
      bytes.addAll(chunk);
    }
    final actual = crypto.computeSha256(bytes);
    if (expectedSha256 != null &&
        expectedSha256.isNotEmpty &&
        actual != expectedSha256) {
      throw const BlobIntegrityException(
        'SHA-256 расшифрованного файла не совпадает с ожидаемым.',
      );
    }
    return Uint8List.fromList(bytes);
  }

  /// Verifies and decrypts in-memory encrypted blob bytes without writing
  /// anything to the blob store (used before atomically installing downloads).
  Future<Uint8List> decryptRawBytes(
    Uint8List encrypted,
    String blobUuid,
    Uint8List dek, {
    String? expectedSha256,
  }) async {
    if (!isValidBlobId(blobUuid)) {
      throw const BlobIntegrityException('Некорректный идентификатор блоба.');
    }
    final bytes = <int>[];
    await for (final chunk in crypto.decryptStream(
      Stream<List<int>>.value(encrypted),
      dek,
      blobUuid,
    )) {
      bytes.addAll(chunk);
    }
    final actual = crypto.computeSha256(bytes);
    if (expectedSha256 != null &&
        expectedSha256.isNotEmpty &&
        actual != expectedSha256) {
      throw const BlobIntegrityException(
        'SHA-256 расшифрованного файла не совпадает с ожидаемым.',
      );
    }
    return Uint8List.fromList(bytes);
  }

  Future<void> deleteBlob(String blobUuid) async {
    if (!isValidBlobId(blobUuid)) return;
    for (final f in [
      blobFile(blobUuid),
      File('${blobFile(blobUuid).path}.part'),
    ]) {
      if (f.existsSync()) {
        try {
          await f.delete();
        } catch (e) {
          SafeLog.warn('Failed to delete blob', name: 'blob');
        }
      }
    }
  }

  /// Deletes the temp folder contents (e.g. the directory a file was in).
  void deleteTempFile(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
      final parent = file.parent;
      if (p.isWithin(tempDir.path, parent.path) && parent.existsSync()) {
        if (parent.listSync().isEmpty) parent.deleteSync(recursive: true);
      }
    } catch (_) {}
  }

  /// Guaranteed sweep of every decrypted temporary artifact.
  Future<void> cleanupTemp() async {
    try {
      if (tempDir.existsSync()) {
        for (final entity in tempDir.listSync()) {
          try {
            entity.deleteSync(recursive: true);
          } catch (_) {}
        }
      }
    } catch (e) {
      SafeLog.warn('Temp cleanup warning', name: 'blob');
    }
  }
}
