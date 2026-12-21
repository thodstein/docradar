import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:path/path.dart' as p;

import '../data/document_repository.dart';

/// Result of an on-device integrity check of the encrypted vault.
class VaultHealthReport {
  const VaultHealthReport({
    required this.checkedAt,
    required this.dbSizeBytes,
    required this.blobFiles,
    required this.attachmentsTotal,
    required this.attachmentsAvailable,
    required this.attachmentsMissing,
    required this.blobsIntegrityFailed,
    required this.thumbsFailed,
    required this.orphanBlobs,
    required this.staleParts,
    required this.encryptedBlobBytes,
    required this.originalBytes,
    required this.trashDocuments,
    required this.trashActionItems,
    required this.expiredTombstones,
    required this.auditRecords,
    required this.issues,
  });

  final DateTime checkedAt;
  final int dbSizeBytes;
  final int blobFiles;
  final int attachmentsTotal;
  final int attachmentsAvailable;
  final int attachmentsMissing;

  /// UUIDs of attachment blobs whose ciphertext failed the SHA-256 / DRB1 check.
  final List<String> blobsIntegrityFailed;

  /// UUIDs of preview thumbnails that could not be decrypted.
  final List<String> thumbsFailed;

  /// `.enc` file names (without the `.enc` suffix) not referenced by any row.
  final List<String> orphanBlobs;

  /// Leftover `.part` files from interrupted transfers / uploads.
  final List<String> staleParts;

  final int encryptedBlobBytes;

  /// Sum of plaintext `size_bytes` for available attachments.
  final int originalBytes;
  final int trashDocuments;
  final int trashActionItems;

  /// Soft-deleted rows older than the 90-day retention window.
  final int expiredTombstones;
  final int auditRecords;

  /// Human-readable list of problems found (`Отсутствует`, `Повреждён`, …).
  final List<String> issues;

  bool get isHealthy => issues.isEmpty;

  /// Ratio of stored ciphertext to plaintext size (1.0 = no overhead).
  double get storageRatio => originalBytes <= 0 ? 1.0 : encryptedBlobBytes / originalBytes;
}

/// Local, offline health check: verifies every encrypted blob and thumbnail,
/// finds missing/orphaned ciphertext files, counts trash tombstones and reports
/// vault sizes. Never sends data anywhere.
class VaultHealthService {
  const VaultHealthService();

  Future<VaultHealthReport> run({
    required VaultRepository repo,
    required File dbFile,
    required Directory blobsDir,
    void Function(double fraction, String stage)? onProgress,
  }) async {
    onProgress?.call(0.02, 'Чтение списка вложений');
    final atts = await repo.db.select(repo.db.attachments).get();
    final referenced = <String>{};
    var available = 0;
    var missing = 0;
    for (final a in atts) {
      if (a.isDeleted != 0) continue;
      referenced.add(a.blobUuid);
      final t = a.thumbBlobUuid;
      if (t != null && t.isNotEmpty) referenced.add(t);
      if (repo.blobs.exists(a.blobUuid)) {
        available++;
      } else {
        missing++;
      }
    }

    final failedBlobs = <String>[];
    final failedThumbs = <String>[];
    final live = atts.where((a) => a.isDeleted == 0).toList();
    var encryptedBytes = 0;
    var originalBytes = 0;
    for (var i = 0; i < live.length; i++) {
      final a = live[i];
      onProgress?.call(0.05 + 0.7 * (i + 1) / (live.length == 0 ? 1 : live.length), 'Проверка файлов: ${i + 1} из ${live.length}');
      if (!repo.blobs.exists(a.blobUuid)) continue;
      encryptedBytes += repo.blobs.blobFile(a.blobUuid).lengthSync();
      try {
        final head = await _readHead(repo.blobs.blobFile(a.blobUuid));
        if (head.length < 4 || head[0] != 0x44 || head[1] != 0x52 || head[2] != 0x42 || head[3] != 0x31) {
          failedBlobs.add(a.blobUuid);
          continue;
        }
        final Uint8List clear = await repo.blobs.decryptBytes(a.blobUuid, repo.dek);
        originalBytes += clear.length;
        final digest = repo.crypto.computeSha256(clear);
        // The stored hash is the plaintext SHA-256 recorded at import time.
        final expected = a.sha256Hash.trim().toLowerCase();
        if (expected.isNotEmpty && expected != digest) {
          failedBlobs.add(a.blobUuid);
        }
      } catch (_) {
        failedBlobs.add(a.blobUuid);
      }
      final thumb = a.thumbBlobUuid;
      if (thumb != null && thumb.isNotEmpty && repo.blobs.exists(thumb)) {
        try {
          await repo.blobs.decryptBytes(thumb, repo.dek);
        } catch (_) {
          failedThumbs.add(thumb);
        }
      }
    }

    onProgress?.call(0.78, 'Поиск осиротевших файлов');
    final onDisk = <String>[];
    final stale = <String>[];
    if (blobsDir.existsSync()) {
      for (final e in blobsDir.listSync(followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        if (name.endsWith('.part')) {
          stale.add(name);
        } else if (name.endsWith('.enc')) {
          onDisk.add(name.substring(0, name.length - 4));
        }
      }
    }
    final orphan = onDisk.where((uuid) => !referenced.contains(uuid)).toList()..sort();

    onProgress?.call(0.9, 'Подсчёт корзины и журнала');
    final now = DateTime.now().millisecondsSinceEpoch;
    final cutoff = now - 90 * 24 * 60 * 60 * 1000;
    final trashDocs = await repo.db.customSelect('SELECT COUNT(*) AS c FROM documents WHERE is_deleted = 1').getSingle();
    final trashItems = await repo.db.customSelect('SELECT COUNT(*) AS c FROM action_items WHERE is_deleted = 1').getSingle();
    final expired = await repo.db.customSelect(
      'SELECT (SELECT COUNT(*) FROM documents WHERE is_deleted = 1 AND deleted_at IS NOT NULL AND deleted_at < ?) + (SELECT COUNT(*) FROM action_items WHERE is_deleted = 1 AND deleted_at IS NOT NULL AND deleted_at < ?) AS c',
      variables: [d.Variable(cutoff), d.Variable(cutoff)],
    ).getSingle();
    final audit = await repo.db.customSelect('SELECT COUNT(*) AS c FROM audit_log').getSingle();

    final issues = <String>[];
    if (missing > 0) issues.add('Нет локально файлов: $missing');
    if (failedBlobs.isNotEmpty) issues.add('Повреждены файлы: ${failedBlobs.length}');
    if (failedThumbs.isNotEmpty) issues.add('Повреждены миниатюры: ${failedThumbs.length}');
    if (orphan.isNotEmpty) issues.add('Осиротевшие файлы: ${orphan.length}');
    if (stale.isNotEmpty) issues.add('Незавершённые загрузки: ${stale.length}');
    onProgress?.call(1.0, 'Проверка завершена');

    return VaultHealthReport(
      checkedAt: DateTime.now(),
      dbSizeBytes: dbFile.existsSync() ? dbFile.lengthSync() : 0,
      blobFiles: onDisk.length,
      attachmentsTotal: live.length,
      attachmentsAvailable: available,
      attachmentsMissing: missing,
      blobsIntegrityFailed: failedBlobs,
      thumbsFailed: failedThumbs,
      orphanBlobs: orphan,
      staleParts: stale,
      encryptedBlobBytes: encryptedBytes,
      originalBytes: originalBytes,
      trashDocuments: (trashDocs.data['c'] as num?)?.toInt() ?? 0,
      trashActionItems: (trashItems.data['c'] as num?)?.toInt() ?? 0,
      expiredTombstones: (expired.data['c'] as num?)?.toInt() ?? 0,
      auditRecords: (audit.data['c'] as num?)?.toInt() ?? 0,
      issues: issues,
    );
  }

  static Future<Uint8List> _readHead(File f) async {
    final raf = await f.open();
    try {
      return await raf.read(21);
    } finally {
      await raf.close();
    }
  }
}
