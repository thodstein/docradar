import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:webdav_client/webdav_client.dart' as dav;

import '../core/crypto/crypto_service.dart';
import '../core/platform/app_paths_resolver.dart';
import '../core/utils/safe_log.dart';
import '../core/sync/sync_auth.dart';

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupFileInfo {
  const BackupFileInfo({
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
  });
  final String name;
  final int sizeBytes;
  final DateTime? modifiedAt;
}

class RestoreResult {
  const RestoreResult({
    required this.vaultId,
    required this.documentsInBackup,
    required this.restoredAt,
    this.previousVaultMovedTo,
  });
  final String vaultId;
  final int documentsInBackup;
  final DateTime restoredAt;
  final String? previousVaultMovedTo;
}

/// Result of verifying an encrypted local `.drbackup` container.
class BackupVerifyResult {
  const BackupVerifyResult({
    required this.name,
    required this.ok,
    required this.sizeBytes,
    this.error,
    this.filesVerified = 0,
  });
  final String name;
  final bool ok;
  final int sizeBytes;
  final String? error;
  final int filesVerified;
}

/// Computes SHA-256 checksums for backup manifest entries (runs in an isolate
/// for real vaults).
Map<String, String> _hashFiles(Map<String, String> relToPath) {
  final out = <String, String>{};
  relToPath.forEach((rel, path) {
    final file = File(path);
    if (file.existsSync())
      out[rel] = sha256.convert(file.readAsBytesSync()).toString();
  });
  return out;
}

/// Encrypted local and WebDAV backups of the whole vault (SQLCipher DB,
/// encrypted blobs and vault_meta.json).
///
/// Container format (`.drbackup`):
///   "DRBK" | u32 BE metaLen | vault_meta.json (plain, contains no secrets) |
///   DRB1-encrypted ZIP (AES-256-GCM, 64 KiB chunks, key = HKDF(DEK,"backup")).
class BackupService {
  BackupService({CryptoService? crypto})
    : crypto = crypto ?? DefaultCryptoService();

  final CryptoService crypto;
  static const _magic = [0x44, 0x52, 0x42, 0x4b]; // DRBK

  String _backupUuid(String vaultId) => 'backup-$vaultId';

  static String timestampName(DateTime now) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'docradar-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}.drbackup';
  }

  /// Creates an encrypted backup file from an unlocked vault directory.
  Future<File> createBackup({
    required Directory vaultDir,
    required Uint8List dek,
    required String vaultId,
    required String dbFileName,
    List<String> notes = const [],
    int documentsCount = 0,
    void Function(String stage)? onStage,
  }) async {
    final now = DateTime.now();
    final work = Directory(
      p.join(vaultDir.path, 'tmp', 'backup_${const Uuid().v4()}'),
    );
    work.createSync(recursive: true);
    File? zipFile;
    try {
      final stageDir = Directory(p.join(work.path, 'stage'));
      final blobsOut = Directory(p.join(stageDir.path, 'blobs'))
        ..createSync(recursive: true);
      onStage?.call('Копирование зашифрованной базы');
      final db = File(p.join(vaultDir.path, dbFileName));
      if (!db.existsSync())
        throw const BackupException('Файл базы данных хранилища не найден.');
      for (final suffix in const ['', '-wal', '-shm']) {
        final f = File('${db.path}$suffix');
        if (f.existsSync())
          await f.copy(p.join(stageDir.path, p.basename(f.path)));
      }
      final metaFile = File(p.join(vaultDir.path, 'vault_meta.json'));
      if (metaFile.existsSync())
        await metaFile.copy(p.join(stageDir.path, 'vault_meta.json'));

      onStage?.call('Копирование зашифрованных файлов');
      final blobsDir = Directory(p.join(vaultDir.path, 'blobs'));
      var blobCount = 0;
      if (blobsDir.existsSync()) {
        for (final entity in blobsDir.listSync()) {
          if (entity is File && entity.path.endsWith('.enc')) {
            await entity.copy(p.join(blobsOut.path, p.basename(entity.path)));
            blobCount++;
          }
        }
      }
      // Staging files are already encrypted (SQLCipher / DRB1 blobs).
      final manifestPath = p.join(stageDir.path, 'backup_manifest.json');
      final relToPath = <String, String>{};
      for (final e in stageDir.listSync(recursive: true, followLinks: false)) {
        if (e is File) {
          final rel = p
              .relative(e.path, from: stageDir.path)
              .replaceAll('\\', '/');
          if (rel != 'backup_manifest.json') relToPath[rel] = e.path;
        }
      }
      onStage?.call('Расчёт контрольных сумм SHA-256');
      final checksums = relToPath.length > 16
          ? await Isolate.run(() => _hashFiles(relToPath))
          : _hashFiles(relToPath);

      final manifest = {
        'format': 2,
        'vault_id': vaultId,
        'created_at': now.millisecondsSinceEpoch,
        'db_file': dbFileName,
        'blobs': blobCount,
        'documents': documentsCount,
        'files_sha256': checksums,
      };
      File(manifestPath).writeAsStringSync(jsonEncode(manifest));

      onStage?.call('Упаковка архива');
      zipFile = File(p.join(work.path, 'payload.zip'));
      final encoder = ZipFileEncoder();
      encoder.create(zipFile.path);
      try {
        for (final e in stageDir.listSync(
          recursive: true,
          followLinks: false,
        )) {
          if (e is File) {
            final rel = p
                .relative(e.path, from: stageDir.path)
                .replaceAll('\\', '/');
            await encoder.addFile(e, rel);
          }
        }
      } finally {
        await encoder.close();
      }

      onStage?.call('Шифрование резервной копии');
      final backupKey = crypto.hkdf(dek, 'backup');
      final encTmp = File(p.join(work.path, 'payload.enc'));
      await DefaultCryptoService().encryptFile(
        zipFile,
        encTmp,
        backupKey,
        _backupUuid(vaultId),
      );

      final metaBytes = metaFile.readAsBytesSync();
      final header = BytesBuilder()
        ..add(_magic)
        ..add([
          metaBytes.length >> 24 & 0xff,
          metaBytes.length >> 16 & 0xff,
          metaBytes.length >> 8 & 0xff,
          metaBytes.length & 0xff,
        ])
        ..add(metaBytes);

      final outDir = Directory(p.join(vaultDir.path, 'backups'))
        ..createSync(recursive: true);
      final target = File(p.join(outDir.path, timestampName(now)));
      final sink = target.openWrite();
      sink.add(header.takeBytes());
      await sink.addStream(encTmp.openRead());
      await sink.flush();
      await sink.close();
      SafeLog.info(
        'Encrypted backup created (${target.lengthSync()} bytes)',
        name: 'backup',
      );
      return target;
    } finally {
      try {
        if (work.existsSync()) work.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Inspects the header of a backup without decrypting it.
  ({Map<String, dynamic> meta, int payloadOffset}) readHeader(Uint8List bytes) {
    if (bytes.length < 8)
      throw const BackupException(
        'Файл не является резервной копией DocRadar.',
      );
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != _magic[i])
        throw const BackupException(
          'Файл не является резервной копией DocRadar.',
        );
    }
    final len =
        (bytes[4] << 24) | (bytes[5] << 16) | (bytes[6] << 8) | bytes[7];
    if (len <= 0 || 8 + len > bytes.length)
      throw const BackupException('Повреждён заголовок резервной копии.');
    final meta = (jsonDecode(utf8.decode(bytes.sublist(8, 8 + len))) as Map)
        .cast<String, dynamic>();
    return (meta: meta, payloadOffset: 8 + len);
  }

  /// Verifies [password] against the vault metadata embedded in [backup] and
  /// returns the unwrapped DEK. Never writes anything to disk.
  Future<Uint8List> unlockBackup(File backup, String password) async {
    final bytes = await backup.readAsBytes();
    final header = readHeader(bytes);
    final meta = header.meta;
    final saltB64 = meta['salt_b64'];
    final kdfJson = meta['kdf'];
    final wrapped = meta['wrapped_dek'];
    if (saltB64 is! String || kdfJson is! Map || wrapped is! Map) {
      throw const BackupException('Заголовок резервной копии неполный.');
    }
    final salt = base64Decode(saltB64);
    final params = KdfParams.fromJson(kdfJson.cast<String, dynamic>());
    final kek = await crypto.deriveKek(
      password,
      Uint8List.fromList(salt),
      params: params,
    );
    try {
      final dek = await crypto.unwrapKey(
        WrappedKey.fromJson(wrapped.cast<String, dynamic>()),
        kek,
      );
      final expectedKcv = meta['vault_kcv'];
      if (expectedKcv is String && crypto.computeKcv(dek) != expectedKcv) {
        throw const BackupException(
          'Контрольная сумма ключа не совпадает. Копия повреждена.',
        );
      }
      return dek;
    } on CryptoException {
      throw const BackupException(
        'Неверный мастер-пароль для этой резервной копии.',
      );
    } finally {
      kek.fillRange(0, kek.length, 0);
    }
  }

  /// Verifies a local backup created by this vault: checks the header, that
  /// the embedded vault KCV matches [dek], decrypts/unpacks into [workDir]
  /// and validates every manifest SHA-256 checksum. The caller deletes
  /// [workDir]; this method never touches the original backup.
  Future<BackupVerifyResult> verifyLocalBackup({
    required File backup,
    required Uint8List dek,
    required Directory workDir,
  }) async {
    final size = backup.existsSync() ? backup.lengthSync() : 0;
    final name = p.basename(backup.path);
    if (!backup.existsSync()) {
      return BackupVerifyResult(
        name: name,
        ok: false,
        sizeBytes: 0,
        error: 'Файл резервной копии не найден.',
      );
    }
    try {
      final header = readHeader(await backup.readAsBytes());
      final expectedKcv = header.meta['vault_kcv'];
      if (expectedKcv is String && expectedKcv != crypto.computeKcv(dek)) {
        return BackupVerifyResult(
          name: name,
          ok: false,
          sizeBytes: size,
          error: 'Копия создана другим хранилищем (не совпадает контрольная сумма ключа).',
        );
      }
      final tree = await unpackBackup(
        backup: backup,
        dek: dek,
        workDir: workDir,
      );
      var files = 0;
      final manifestFile = File(p.join(tree.path, 'backup_manifest.json'));
      if (manifestFile.existsSync()) {
        try {
          final manifest = (jsonDecode(
            await manifestFile.readAsString(),
          ) as Map).cast<String, dynamic>();
          files = ((manifest['files_sha256'] as Map?) ?? const {}).length;
        } catch (_) {}
      }
      return BackupVerifyResult(
        name: name,
        ok: true,
        sizeBytes: size,
        filesVerified: files,
      );
    } on BackupException catch (e) {
      return BackupVerifyResult(
        name: name,
        ok: false,
        sizeBytes: size,
        error: e.message,
      );
    } catch (e) {
      return BackupVerifyResult(
        name: name,
        ok: false,
        sizeBytes: size,
        error: 'Ошибка проверки: ${e.runtimeType}',
      );
    }
  }

  /// Decrypts [backup] (DEK obtained via [unlockBackup]) and unpacks it into a
  /// temporary staging directory inside [workDir]. Caller deletes [workDir].
  Future<Directory> unpackBackup({
    required File backup,
    required Uint8List dek,
    required Directory workDir,
    void Function(String stage)? onStage,
  }) async {
    workDir.createSync(recursive: true);
    final bytes = await backup.readAsBytes();
    final header = readHeader(bytes);
    final vaultId = header.meta['vault_id'].toString();
    final encTmp = File(p.join(workDir.path, 'payload.enc'));
    await encTmp.writeAsBytes(bytes.sublist(header.payloadOffset), flush: true);
    onStage?.call('Расшифровка копии');
    final zipTmp = File(p.join(workDir.path, 'payload.zip'));
    final key = crypto.hkdf(dek, 'backup');
    try {
      await DefaultCryptoService().decryptFile(
        encTmp,
        zipTmp,
        key,
        _backupUuid(vaultId),
      );
    } on CryptoException {
      throw const BackupException(
        'Не удалось расшифровать резервную копию: файл повреждён или изменён.',
      );
    } finally {
      key.fillRange(0, key.length, 0);
    }
    onStage?.call('Распаковка архива');
    final archive = ZipDecoder().decodeBytes(await zipTmp.readAsBytes());
    final out = Directory(p.join(workDir.path, 'unpacked'));
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final name = f.name.replaceAll('\\', '/');
      if (name.contains('..') || name.startsWith('/')) continue;
      final target = File(p.join(out.path, name));
      target.parent.createSync(recursive: true);
      await target.writeAsBytes(f.content as List<int>, flush: true);
    }
    if (!File(p.join(out.path, 'vault_meta.json')).existsSync()) {
      throw const BackupException('В архиве отсутствует vault_meta.json.');
    }
    // Verify the manifest checksums (SHA-256) so tampered or truncated
    // backups are rejected before they can replace the live vault.
    final manifestFile = File(p.join(out.path, 'backup_manifest.json'));
    if (manifestFile.existsSync()) {
      try {
        final man = (jsonDecode(manifestFile.readAsStringSync()) as Map)
            .cast<String, dynamic>();
        final sums = man['files_sha256'];
        if (sums is Map) {
          for (final entry in sums.entries) {
            final target = File(p.join(out.path, entry.key.toString()));
            if (!target.existsSync()) {
              throw const BackupException(
                'Резервная копия неполная: отсутствует файл из манифеста.',
              );
            }
            final actual = sha256
                .convert(await target.readAsBytes())
                .toString();
            if (actual != entry.value.toString()) {
              throw const BackupException(
                'Контрольная сумма SHA-256 файла копии не совпадает. Копия повреждена.',
              );
            }
          }
        }
      } on BackupException {
        rethrow;
      } catch (_) {}
    }
    return out;
  }

  /// Restores a backup over [vaultDir] (must be locked / closed). The existing
  /// vault directory is moved aside to `<vaultDir>.pre-restore-<ts>` rather
  /// than deleted, so nothing is lost silently.
  Future<RestoreResult> restoreBackup({
    required File backup,
    required Uint8List dek,
    required Directory vaultDir,
    void Function(String stage)? onStage,
  }) async {
    final workRoot = Directory(
      p.join(
        AppPathsResolver.tempRoot.path,
        'docradar_restore_${const Uuid().v4()}',
      ),
    );
    try {
      final unpacked = await unpackBackup(
        backup: backup,
        dek: dek,
        workDir: workRoot,
        onStage: onStage,
      );
      final stamp = DateTime.now().millisecondsSinceEpoch;
      // Stage the restored tree next to the live vault, preserving device-local
      // state (device identity, private workspace PINs, TLS identity, sync
      // transport cursors, logs and backups) so pairings/pins keep working.
      if (vaultDir.existsSync()) {
        await _copyLocalState(vaultDir, unpacked);
      }
      final staged = Directory('${vaultDir.path}.restore-stage-$stamp');
      if (staged.existsSync()) staged.deleteSync(recursive: true);
      try {
        await _copyDir(unpacked, staged);
      } catch (e) {
        try {
          if (staged.existsSync()) staged.deleteSync(recursive: true);
        } catch (_) {}
        throw BackupException('Не удалось подготовить восстановление: $e');
      }
      Directory? movedTo;
      if (vaultDir.existsSync()) {
        movedTo = Directory('${vaultDir.path}.pre-restore-$stamp');
        try {
          await vaultDir.rename(movedTo.path);
        } catch (_) {
          try {
            if (staged.existsSync()) staged.deleteSync(recursive: true);
          } catch (_) {}
          rethrow;
        }
      }
      try {
        await staged.rename(vaultDir.path);
      } catch (e) {
        // Roll back: put the previous vault back and clean the staging tree.
        try {
          if (vaultDir.existsSync()) vaultDir.deleteSync(recursive: true);
        } catch (_) {}
        try {
          if (movedTo != null && movedTo.existsSync()) {
            await movedTo.rename(vaultDir.path);
          }
        } catch (_) {}
        try {
          if (staged.existsSync()) staged.deleteSync(recursive: true);
        } catch (_) {}
        throw BackupException('Не удалось заменить хранилище: $e');
      }
      final meta = (jsonDecode(
        File(p.join(vaultDir.path, 'vault_meta.json')).readAsStringSync(),
      ) as Map).cast<String, dynamic>();
      var docs = 0;
      try {
        final manifestFile = File(
          p.join(unpacked.path, 'backup_manifest.json'),
        );
        if (manifestFile.existsSync()) {
          final man = (jsonDecode(manifestFile.readAsStringSync()) as Map)
              .cast<String, dynamic>();
          docs = (man['documents'] as num?)?.toInt() ?? 0;
        }
      } catch (_) {}
      SafeLog.info('Vault restored from backup', name: 'backup');
      return RestoreResult(
        vaultId: meta['vault_id'].toString(),
        documentsInBackup: docs,
        restoredAt: DateTime.now(),
        previousVaultMovedTo: movedTo?.path,
      );
    } finally {
      try {
        if (workRoot.existsSync()) workRoot.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _copyLocalState(Directory from, Directory to) async {
    for (final name in const [
      'device.json',
      'private_workspaces.json',
      'sync_log.json',
      'transport_state.json',
    ]) {
      final src = File(p.join(from.path, name));
      if (src.existsSync()) {
        await src.copy(p.join(to.path, name));
      }
    }
    for (final name in const ['lan_tls', 'backups']) {
      final src = Directory(p.join(from.path, name));
      if (src.existsSync()) {
        await _copyDir(src, Directory(p.join(to.path, name)));
      }
    }
  }

  Future<void> _copyDir(Directory from, Directory to) async {
    await for (final e in from.list(recursive: true, followLinks: false)) {
      final rel = p.relative(e.path, from: from.path);
      final target = p.join(to.path, rel);
      if (e is Directory) {
        Directory(target).createSync(recursive: true);
      } else if (e is File) {
        File(target).parent.createSync(recursive: true);
        await e.copy(target);
      }
    }
  }

  /// Copies a finished backup into `vault/backups` under a chosen name.
  Future<File> keepLocalCopy(
    File backup,
    Directory vaultDir, {
    String? name,
  }) async {
    final outDir = Directory(p.join(vaultDir.path, 'backups'))
      ..createSync(recursive: true);
    final target = File(p.join(outDir.path, name ?? p.basename(backup.path)));
    if (target.existsSync() && target.path != backup.path)
      await target.delete();
    if (target.path != backup.path) await backup.copy(target.path);
    return target;
  }

  List<BackupFileInfo> listLocalBackups(Directory vaultDir) {
    final dir = Directory(p.join(vaultDir.path, 'backups'));
    if (!dir.existsSync()) return const [];
    final items =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.drbackup'))
            .map((f) {
              final st = f.statSync();
              return BackupFileInfo(
                name: p.basename(f.path),
                sizeBytes: st.size,
                modifiedAt: st.modified,
              );
            })
            .toList()
          ..sort((a, b) => b.name.compareTo(a.name));
    return items;
  }

  Future<void> deleteLocalBackup(Directory vaultDir, String name) async {
    final f = File(p.join(vaultDir.path, 'backups', p.basename(name)));
    if (f.existsSync()) await f.delete();
  }

  /// Keeps only the newest [keep] backups in `vault/backups` (local rotation)
  /// and returns the number of pruned files.
  int rotateLocalBackups(Directory vaultDir, {int keep = 10}) {
    if (keep < 1) return 0;
    final items = listLocalBackups(vaultDir);
    var removed = 0;
    for (final old in items.skip(keep)) {
      try {
        final f = File(p.join(vaultDir.path, 'backups', old.name));
        if (f.existsSync()) {
          f.deleteSync();
          removed++;
        }
      } catch (_) {}
    }
    return removed;
  }

  // ---------------------------------------------------------------------------
  // WebDAV (user-provided server, e.g. Nextcloud/Yandex.Disk/self-hosted)
  // ---------------------------------------------------------------------------

  dav.Client _dav(String url, String user, String password) {
    final client = dav.newClient(
      url,
      user: user,
      password: password,
      debug: false,
    );
    client.setConnectTimeout(15000);
    client.setSendTimeout(120000);
    client.setReceiveTimeout(120000);
    return client;
  }

  Future<bool> testWebDav({
    required String url,
    required String user,
    required String password,
  }) async {
    try {
      final client = _dav(url, user, password);
      await client.ping();
      return true;
    } catch (e) {
      SafeLog.warn('WebDAV ping failed: ${e.runtimeType}', name: 'backup');
      return false;
    }
  }

  /// Uploads [backup] into `<folder>/<name>` and prunes old backups beyond
  /// [retention]. The file is already end-to-end encrypted before upload.
  Future<void> uploadWebDav({
    required File backup,
    required String url,
    required String user,
    required String password,
    String folder = 'docradar-backups',
    int retention = 7,
    void Function(String stage)? onStage,
  }) async {
    final client = _dav(url, user, password);
    final cleanFolder = folder.replaceAll(RegExp(r'^/+|/+$'), '');
    final remoteDir = cleanFolder.isEmpty ? '/' : '/$cleanFolder';
    try {
      onStage?.call('Подключение к WebDAV');
      await client.ping();
      try {
        await client.mkdirAll(remoteDir);
      } catch (_) {}
      final bytes = await backup.readAsBytes();
      onStage?.call('Загрузка резервной копии на сервер');
      await client.write('$remoteDir/${p.basename(backup.path)}', bytes);
      if (retention > 0) {
        try {
          final files = await client.readDir(remoteDir);
          final backups =
              files.where((f) => (f.name ?? '').endsWith('.drbackup')).toList()
                ..sort((a, b) {
                  final an = a.name ?? '';
                  final bn = b.name ?? '';
                  return bn.compareTo(an);
                });
          for (final old in backups.skip(retention)) {
            final name = old.name;
            if (name == null || name.isEmpty) continue;
            try {
              await client.remove('$remoteDir/$name');
            } catch (_) {}
          }
        } catch (_) {}
      }
      SafeLog.info('Backup uploaded to WebDAV', name: 'backup');
    } catch (e) {
      throw BackupException(
        'WebDAV: не удалось загрузить копию (${e.runtimeType}). Проверьте адрес, логин и пароль приложения.',
      );
    }
  }

  Future<List<BackupFileInfo>> listWebDav({
    required String url,
    required String user,
    required String password,
    String folder = 'docradar-backups',
  }) async {
    final client = _dav(url, user, password);
    final remoteDir = '/${folder.replaceAll(RegExp(r'^/+|/+$'), '')}';
    try {
      final files = await client.readDir(remoteDir);
      return files
          .where((f) => (f.name ?? '').endsWith('.drbackup'))
          .map(
            (f) => BackupFileInfo(
              name: f.name!,
              sizeBytes: f.size ?? 0,
              modifiedAt: f.mTime,
            ),
          )
          .toList()
        ..sort((a, b) => b.name.compareTo(a.name));
    } catch (e) {
      throw BackupException(
        'WebDAV: не удалось получить список копий (${e.runtimeType}).',
      );
    }
  }

  Future<File> downloadWebDav({
    required String name,
    required String url,
    required String user,
    required String password,
    required Directory targetDir,
    String folder = 'docradar-backups',
  }) async {
    final client = _dav(url, user, password);
    final remoteDir = '/${folder.replaceAll(RegExp(r'^/+|/+$'), '')}';
    try {
      final bytes = await client.read('$remoteDir/${p.basename(name)}');
      targetDir.createSync(recursive: true);
      final out = File(
        p.join(
          targetDir.path,
          'webdav_${SyncAuth.sha256Hex(bytes).substring(0, 8)}_${p.basename(name)}',
        ),
      );
      await out.writeAsBytes(Uint8List.fromList(bytes), flush: true);
      return out;
    } catch (e) {
      throw BackupException(
        'WebDAV: не удалось скачать копию (${e.runtimeType}).',
      );
    }
  }
}
