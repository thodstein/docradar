import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class IncrementalBackupException implements Exception {
  const IncrementalBackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class IncrementalBackupResult {
  const IncrementalBackupResult({
    required this.file,
    required this.backupId,
    required this.createdAt,
    required this.newBlobUuids,
    required this.knownBlobUuids,
    required this.fileCount,
    required this.totalBytes,
  });

  final File file;
  final String backupId;
  final DateTime createdAt;
  final List<String> newBlobUuids;

  /// Full cumulative inventory after this backup (pass to the next run).
  final Set<String> knownBlobUuids;
  final int fileCount;
  final int totalBytes;
}

class IncrementalRestoreResult {
  const IncrementalRestoreResult({
    required this.vaultId,
    required this.dbFile,
    required this.latestBackupId,
    required this.restoredBlobs,
    required this.restoredFiles,
    required this.verifiedHashes,
  });

  final String vaultId;
  final String dbFile;
  final String latestBackupId;
  final int restoredBlobs;
  final int restoredFiles;
  final Map<String, String> verifiedHashes;
}

/// Incremental `.drbak` v2 backups: every container holds a consistent
/// encrypted SQLCipher DB snapshot, `vault_meta.json` and only new encrypted
/// `.enc` blobs that were not in the previous known inventory. Restore takes
/// the whole chain, verifies every SHA-256 and reconstructs a clean vault dir.
class IncrementalBackupService {
  IncrementalBackupService({Uuid? uuid}) : _uuid = uuid ?? const Uuid();
  final Uuid _uuid;

  static String _sha(Uint8List bytes) => sha256.convert(bytes).toString();

  /// Reads the newest `.drbak` manifest in [outputDir] to continue an
  /// incremental chain (known blob inventory + previous backup id).
  Future<({String? backupId, Set<String> knownBlobs})> latestState(
    Directory outputDir, {
    String? vaultId,
  }) async {
    try {
      if (!outputDir.existsSync()) {
        return (backupId: null, knownBlobs: <String>{});
      }
      bool sameVault(Object? id) =>
          vaultId == null ||
          vaultId.isEmpty ||
          (id ?? '').toString() == vaultId;
      // Fast path: latest manifest is mirrored in a tiny JSON sidecar so
      // continuing a chain never decompresses a multi-GB container.
      final sidecar = File(p.join(outputDir.path, '.drbak_state.json'));
      if (sidecar.existsSync()) {
        try {
          final state = (jsonDecode(await sidecar.readAsString()) as Map)
              .cast<String, dynamic>();
          if (state['format'] == 2 &&
              state['kind'] == 'drbak_state' &&
              state['backup_id'] != null &&
              sameVault(state['vault_id'])) {
            final id = state['backup_id'].toString();
            // Trust the sidecar only while its referenced backup file still
            // exists (otherwise the chain would point at a deleted base).
            final hasBackup = outputDir.listSync().whereType<File>().any(
              (f) =>
                  f.path.toLowerCase().endsWith('.drbak') &&
                  p.basename(f.path).contains(id),
            );
            if (hasBackup) {
              return (
                backupId: id,
                knownBlobs: (state['known_blobs'] as List? ?? const [])
                    .map((e) => e.toString())
                    .toSet(),
              );
            }
          }
        } catch (_) {}
      }
      final files =
          outputDir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.toLowerCase().endsWith('.drbak'))
              .toList()
            ..sort(
              (a, b) => b.lastModifiedSync().millisecondsSinceEpoch.compareTo(
                a.lastModifiedSync().millisecondsSinceEpoch,
              ),
            );
      for (final file in files) {
        try {
          final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
          final entry = archive.files
              .where((e) => e.isFile && e.name == 'manifest.json')
              .firstOrNull;
          if (entry == null) continue;
          final manifest = (jsonDecode(
            utf8.decode(entry.content as List<int>),
          ) as Map).cast<String, dynamic>();
          if (manifest['format'] != 2 || manifest['kind'] != 'drbak') {
            continue;
          }
          if (!sameVault(manifest['vault_id'])) {
            continue;
          }
          final known = (manifest['known_blobs'] as List? ?? const [])
              .map((e) => e.toString())
              .toSet();
          return (
            backupId: manifest['backup_id']?.toString(),
            knownBlobs: known,
          );
        } catch (_) {
          continue;
        }
      }
    } catch (_) {}
    return (backupId: null, knownBlobs: <String>{});
  }

  Future<IncrementalBackupResult> createIncrementalBackup({
    required Directory vaultDir,
    required String vaultId,
    required String dbFileName,
    required Directory outputDir,
    Set<String> previouslyBackedUpBlobs = const {},
    String? previousBackupId,
    DateTime? now,
  }) async {
    final db = File(p.join(vaultDir.path, dbFileName));
    if (!db.existsSync()) {
      throw const IncrementalBackupException(
        'Файл зашифрованной базы данных не найден.',
      );
    }
    outputDir.createSync(recursive: true);
    final created = now ?? DateTime.now();
    final backupId = _uuid.v4();
    final timestamp =
        '${created.year}${_two(created.month)}${_two(created.day)}-${_two(created.hour)}${_two(created.minute)}${_two(created.second)}';
    final outFile = File(
      p.join(outputDir.path, 'docradar-$timestamp-$backupId.drbak'),
    );
    final stage = Directory(p.join(outputDir.path, '.drbak_tmp_$backupId'));
    stage.createSync(recursive: true);
    try {
      Directory(p.join(stage.path, 'db')).createSync(recursive: true);
      final filesSha = <String, String>{};
      for (final suffix in const ['', '-wal', '-shm']) {
        final f = File('${db.path}$suffix');
        if (!f.existsSync()) continue;
        final bytes = await f.readAsBytes();
        final rel = 'db/${p.basename(f.path)}';
        await File(p.join(stage.path, rel)).writeAsBytes(bytes, flush: true);
        filesSha[rel] = _sha(bytes);
      }
      final meta = File(p.join(vaultDir.path, 'vault_meta.json'));
      if (meta.existsSync()) {
        final bytes = await meta.readAsBytes();
        await File(p.join(stage.path, 'vault_meta.json'))
            .writeAsBytes(bytes, flush: true);
        filesSha['vault_meta.json'] = _sha(bytes);
      }
      final blobsDir = Directory(p.join(vaultDir.path, 'blobs'));
      final known = {...previouslyBackedUpBlobs};
      final newBlobs = <String>[];
      if (blobsDir.existsSync()) {
        for (final entity in blobsDir.listSync()) {
          if (entity is! File || !entity.path.endsWith('.enc')) continue;
          final uuid = p.basenameWithoutExtension(entity.path);
          known.add(uuid);
          if (previouslyBackedUpBlobs.contains(uuid)) continue;
          final bytes = await entity.readAsBytes();
          final rel = 'blobs/${p.basename(entity.path)}';
          final target = File(p.join(stage.path, rel));
          target.parent.createSync(recursive: true);
          await target.writeAsBytes(bytes, flush: true);
          filesSha[rel] = _sha(bytes);
          newBlobs.add(uuid);
        }
      }
      newBlobs.sort();
      final manifest = {
        'format': 2,
        'kind': 'drbak',
        'backup_id': backupId,
        'created_at': created.millisecondsSinceEpoch,
        'vault_id': vaultId,
        'db_file': dbFileName,
        'previous_backup_id': previousBackupId,
        'new_blobs': newBlobs,
        'known_blobs': known.toList()..sort(),
        'files_sha256': filesSha,
      };
      final manifestFile = File(p.join(stage.path, 'manifest.json'));
      await manifestFile.writeAsString(jsonEncode(manifest), flush: true);
      final encoder = ZipFileEncoder();
      encoder.create(outFile.path);
      try {
        for (final e in stage.listSync(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = p
              .relative(e.path, from: stage.path)
              .replaceAll('\\', '/');
          await encoder.addFile(e, rel);
        }
      } finally {
        await encoder.close();
      }
      final stateFile = File(p.join(outputDir.path, '.drbak_state.json'));
      final stateTmp = File('${stateFile.path}.tmp');
      await stateTmp.writeAsString(
        jsonEncode({
          'format': 2,
          'kind': 'drbak_state',
          'vault_id': vaultId,
          'backup_id': backupId,
          'known_blobs': known.toList()..sort(),
        }),
        flush: true,
      );
      if (stateFile.existsSync()) await stateFile.delete();
      await stateTmp.rename(stateFile.path);
      final result = IncrementalBackupResult(
        file: outFile,
        backupId: backupId,
        createdAt: created,
        newBlobUuids: newBlobs,
        knownBlobUuids: known,
        fileCount: filesSha.length,
        totalBytes: outFile.lengthSync(),
      );
      return result;
    } finally {
      try {
        if (stage.existsSync()) stage.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Verifies and restores a chain of `.drbak` files into [targetVaultDir]
  /// (created fresh or cleaned before restore). Returns counted files/hashes.
  Future<IncrementalRestoreResult> restoreChain({
    required List<File> chain,
    required Directory targetVaultDir,
  }) async {
    if (chain.isEmpty) {
      throw const IncrementalBackupException('Цепочка резервных копий пуста.');
    }
    final manifests =
        <
          ({
            File file,
            Map<String, dynamic> manifest,
            int createdAt,
            Map<String, Uint8List> contents,
          })
        >[];
    for (final file in chain) {
      if (!file.existsSync()) {
        throw IncrementalBackupException('Файл не найден: ${file.path}');
      }
      final Archive archive;
      final Map<String, Uint8List> map = {};
      try {
        archive = ZipDecoder().decodeBytes(await file.readAsBytes());
        for (final entry in archive.files) {
          if (!entry.isFile) continue;
          final name = entry.name.replaceAll('\\', '/');
          if (name.startsWith('/') || name.split('/').contains('..')) {
            throw const IncrementalBackupException(
              'Подозрительный путь внутри резервной копии.',
            );
          }
          map[name] = Uint8List.fromList(entry.content as List<int>);
        }
      } on IncrementalBackupException {
        rethrow;
      } catch (_) {
        throw const IncrementalBackupException(
          'Повреждённый контейнер резервной копии (.drbak).',
        );
      }
      final manifestBytes = map['manifest.json'];
      if (manifestBytes == null) {
        throw const IncrementalBackupException('В копии нет manifest.json.');
      }
      final manifest = (jsonDecode(utf8.decode(manifestBytes)) as Map)
          .cast<String, dynamic>();
      if (manifest['format'] != 2 || manifest['kind'] != 'drbak') {
        throw const IncrementalBackupException(
          'Неподдерживаемый формат .drbak.',
        );
      }
      final checks =
          (manifest['files_sha256'] as Map?)?.cast<String, dynamic>() ?? {};
      for (final entry in checks.entries) {
        final data = map[entry.key];
        if (data == null) {
          throw IncrementalBackupException(
            'В копии отсутствует файл ${entry.key}.',
          );
        }
        if (_sha(data) != entry.value.toString()) {
          throw IncrementalBackupException(
            'SHA-256 не совпадает для ${entry.key}: копия повреждена.',
          );
        }
      }
      manifests.add((
        file: file,
        manifest: manifest,
        createdAt: (manifest['created_at'] as num?)?.toInt() ?? 0,
        contents: map,
      ));
    }
    manifests.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final latest = manifests.last;
    final vaultId = (latest.manifest['vault_id'] ?? '').toString();
    if (vaultId.isEmpty) {
      throw const IncrementalBackupException('В манифесте нет vault_id.');
    }
    for (final m in manifests) {
      if ((m.manifest['vault_id'] ?? '').toString() != vaultId) {
        throw const IncrementalBackupException(
          'Копии в цепочке принадлежат разным хранилищам.',
        );
      }
    }
    // Require a complete chain: earliest backup must be a root, every next
    // manifest must reference its immediate predecessor by id.
    final firstPrev = (manifests.first.manifest['previous_backup_id'] ?? '')
        .toString()
        .trim();
    if (firstPrev.isNotEmpty) {
      throw const IncrementalBackupException(
        'Цепочка инкрементальных копий неполная: выберите более раннюю копию.',
      );
    }
    for (var i = 1; i < manifests.length; i++) {
      final prevId = (manifests[i - 1].manifest['backup_id'] ?? '')
          .toString()
          .trim();
      final linked = (manifests[i].manifest['previous_backup_id'] ?? '')
          .toString()
          .trim();
      if (prevId.isEmpty || linked != prevId) {
        throw const IncrementalBackupException(
          'Цепочка инкрементальных копий разорвана или неполная.',
        );
      }
    }
    final expectedBlobs = (latest.manifest['known_blobs'] as List? ?? const [])
        .map((e) => e.toString())
        .toSet();
    final presentBlobs = <String>{};
    for (final m in manifests) {
      for (final name in m.contents.keys) {
        if (name.startsWith('blobs/')) {
          presentBlobs.add(p.basenameWithoutExtension(name));
        }
      }
    }
    if (!expectedBlobs.every(presentBlobs.contains)) {
      throw const IncrementalBackupException(
        'В выбранной цепочке отсутствуют блобы из последнего манифеста.',
      );
    }
    final staging = Directory(
      '${targetVaultDir.path}.restore_tmp_${DateTime.now().microsecondsSinceEpoch}',
    );
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);
    final backupOld = Directory(
      '${targetVaultDir.path}.restore_old_${DateTime.now().microsecondsSinceEpoch}',
    );
    final restoredBlobs = <String>{};
    final verified = <String, String>{};
    var restoredFiles = 0;
    try {
      final blobsDir = Directory(p.join(staging.path, 'blobs'))
        ..createSync(recursive: true);
      for (final m in manifests) {
        m.contents.forEach((name, bytes) {
          if (!name.startsWith('blobs/')) return;
          final file = File(p.join(blobsDir.path, p.basename(name)));
          file.writeAsBytesSync(bytes, flush: true);
          restoredBlobs.add(p.basenameWithoutExtension(name));
          verified[name] = _sha(bytes);
        });
      }
      latest.contents.forEach((name, bytes) {
        if (!name.startsWith('db/') && name != 'vault_meta.json') return;
        final target = name == 'vault_meta.json'
            ? File(p.join(staging.path, 'vault_meta.json'))
            : File(p.join(staging.path, p.basename(name)));
        target.parent.createSync(recursive: true);
        target.writeAsBytesSync(bytes, flush: true);
        verified[name] = _sha(bytes);
        restoredFiles++;
      });
      final dbFileName = (latest.manifest['db_file'] ?? '').toString();
      if (dbFileName.isEmpty ||
          !File(p.join(staging.path, dbFileName)).existsSync()) {
        throw const IncrementalBackupException(
          'В последней копии отсутствует файл базы данных.',
        );
      }
      // Verify the complete staged tree BEFORE replacing the target vault.
      if (targetVaultDir.existsSync()) {
        targetVaultDir.renameSync(backupOld.path);
      }
      try {
        staging.renameSync(targetVaultDir.path);
      } catch (_) {
        if (!targetVaultDir.existsSync() && backupOld.existsSync()) {
          backupOld.renameSync(targetVaultDir.path);
        }
        rethrow;
      }
      if (backupOld.existsSync()) backupOld.deleteSync(recursive: true);
      return IncrementalRestoreResult(
        vaultId: vaultId,
        dbFile: dbFileName,
        latestBackupId: (latest.manifest['backup_id'] ?? '').toString(),
        restoredBlobs: restoredBlobs.length,
        restoredFiles: restoredFiles,
        verifiedHashes: verified,
      );
    } catch (_) {
      try {
        if (!targetVaultDir.existsSync() && backupOld.existsSync()) {
          backupOld.renameSync(targetVaultDir.path);
        }
      } catch (_) {}
      rethrow;
    } finally {
      try {
        if (staging.existsSync()) staging.deleteSync(recursive: true);
      } catch (_) {}
      try {
        if (backupOld.existsSync() && targetVaultDir.existsSync()) {
          backupOld.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}
