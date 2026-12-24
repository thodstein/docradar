import 'dart:io';
import 'dart:typed_data';

import 'dart:async';

import 'package:drift/drift.dart' as d;

import '../../../data/document_repository.dart';
import '../../database/app_database.dart';

class BlobCacheException implements Exception {
  const BlobCacheException(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef PagePreviewDownloader = Future<Uint8List?> Function(
  String blobUuid,
  int pageIndex,
  int dpi,
);
typedef EncryptedBlobDownloader = Future<Uint8List?> Function(
  String blobUuid, {
  int priority,
  void Function(double)? onProgress,
});

/// On-demand client cache: priority-0 original download (for LAN page/blob
/// APIs), LRU eviction that never touches pinned/unsynced originals, and
/// safe Auto-Offload after `synced_to_primary = 1`.
class BlobCacheManager {
  BlobCacheManager({
    required this.repo,
    this.pageDownloader,
    this.encryptedDownloader,
    this.isHotDocument,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final VaultRepository repo;
  final PagePreviewDownloader? pageDownloader;
  final EncryptedBlobDownloader? encryptedDownloader;

  /// Android auto-pin option: returns true for urgent docs that must stay
  /// pinned offline (red/orange/yellow traffic lights, open prescriptions).
  final FutureOr<bool> Function(String documentId)? isHotDocument;
  final DateTime Function() _now;

  AppDatabase get db => repo.db;
  int _nowMs() => _now().millisecondsSinceEpoch;

  Future<Attachment?> _attachment(String id) => (db.select(
    db.attachments,
  )..where((t) => t.id.equals(id) & t.isDeleted.equals(0))).getSingleOrNull();

  Future<Document?> _doc(String id) => (db.select(
    db.documents,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<bool> _isPinned(Attachment att) async {
    final doc = await _doc(att.documentId);
    if (doc == null) return true;
    if (doc.isPinnedOffline == 1 || doc.isLocked == 1) return true;
    final hotCheck = isHotDocument;
    if (hotCheck != null && await hotCheck(att.documentId)) return true;
    if (doc.folderId == null) return false;
    final folder = await (db.select(
      db.archiveFolders,
    )..where((t) => t.id.equals(doc.folderId!))).getSingleOrNull();
    return folder?.isPinnedOffline == 1;
  }

  Future<void> _patchAttachment(
    String attachmentId, {
    bool? isCachedLocally,
    bool? syncedToPrimary,
    int? lastAccessedAt,
    String? localState,
  }) async {
    await (db.update(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).write(
      AttachmentsCompanion(
        isCachedLocally: isCachedLocally == null
            ? const d.Value.absent()
            : d.Value(isCachedLocally ? 1 : 0),
        syncedToPrimary: syncedToPrimary == null
            ? const d.Value.absent()
            : d.Value(syncedToPrimary ? 1 : 0),
        lastAccessedAt: lastAccessedAt == null
            ? const d.Value.absent()
            : d.Value(lastAccessedAt),
        localState: localState == null
            ? const d.Value.absent()
            : d.Value(localState),
        hlcUpdatedAt: d.Value(repo.clock.tick()),
      ),
    );
    await repo.logSyncChange(
      'attachment',
      attachmentId,
      table: 'attachments',
      pk: ['id'],
      pkValues: [attachmentId],
    );
  }

  /// Fetches one compressed page preview from the primary vault (LAN/VPN).
  Future<Uint8List> fetchRemotePagePreview(
    String attachmentId,
    int pageIndex, {
    int dpi = 120,
  }) async {
    final att = await _attachment(attachmentId);
    if (att == null) throw const BlobCacheException('Вложение не найдено.');
    final downloader = pageDownloader;
    if (downloader == null) {
      throw const BlobCacheException('Канал к ПК не настроен.');
    }
    final bytes = await downloader(att.blobUuid, pageIndex, dpi);
    if (bytes == null || bytes.isEmpty) {
      throw const BlobCacheException('ПК недоступен: страница не получена.');
    }
    await _patchAttachment(att.id, lastAccessedAt: _nowMs());
    return bytes;
  }

  /// Guarantees the decrypted original is available locally. Remote download
  /// uses priority 0 (jumps ahead of background sync) and resume-aware callback
  /// at the transport layer. Returns plaintext bytes.
  Future<Uint8List> ensureOriginalAvailable(
    String attachmentId, {
    void Function(double)? onProgress,
  }) async {
    final att = await _attachment(attachmentId);
    if (att == null) throw const BlobCacheException('Вложение не найдено.');
    try {
      if (repo.blobs.exists(att.blobUuid)) {
        try {
          final plain = await repo.blobs.decryptBytes(
            att.blobUuid,
            repo.dek,
            expectedSha256: att.sha256Hash,
          );
          await _patchAttachment(
            att.id,
            isCachedLocally: true,
            localState: 'available',
            lastAccessedAt: _nowMs(),
          );
          onProgress?.call(1);
          return plain;
        } catch (_) {
          // Corrupt cached copy: drop it and fetch a fresh original.
          await repo.blobs.deleteBlob(att.blobUuid);
          await _patchAttachment(
            att.id,
            isCachedLocally: false,
            localState: 'missing',
          );
        }
      }
      final downloader = encryptedDownloader;
      if (downloader == null) {
        throw const BlobCacheException('Канал к ПК не настроен.');
      }
      onProgress?.call(0.05);
      final encrypted = await downloader(
        att.blobUuid,
        priority: 0,
        onProgress: onProgress,
      );
      if (encrypted == null || encrypted.isEmpty) {
        throw const BlobCacheException('Не удалось скачать оригинал с ПК.');
      }
      // Verify ciphertext + SHA-256 in memory before touching the blob store.
      final plain = await repo.blobs.decryptRawBytes(
        encrypted,
        att.blobUuid,
        repo.dek,
        expectedSha256: att.sha256Hash,
      );
      repo.blobs.blobsDir.createSync(recursive: true);
      final target = repo.blobs.blobFile(att.blobUuid);
      final part = File('${target.path}.part');
      try {
        await part.writeAsBytes(encrypted, flush: true);
        if (target.existsSync()) target.deleteSync();
        await part.rename(target.path);
      } catch (_) {
        try {
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
        rethrow;
      }
      await _patchAttachment(
        att.id,
        isCachedLocally: true,
        syncedToPrimary: true,
        localState: 'available',
        lastAccessedAt: _nowMs(),
      );
      onProgress?.call(1);
      return plain;
    } on BlobCacheException {
      rethrow;
    } catch (e) {
      throw BlobCacheException('Ошибка получения оригинала: ${e.runtimeType}');
    }
  }

  /// Enforced offline pin for one document or all documents of a folder.
  Future<void> markSyncedToPrimary(String attachmentId, bool synced) async {
    final att = await _attachment(attachmentId);
    if (att == null) throw const BlobCacheException('Вложение не найдено.');
    await _patchAttachment(
      att.id,
      syncedToPrimary: synced,
      lastAccessedAt: _nowMs(),
    );
  }

  Future<int> markFolderPinnedOffline(String folderId, bool pinned) async {
    final folder = await (db.select(
      db.archiveFolders,
    )..where((t) => t.id.equals(folderId))).getSingleOrNull();
    if (folder == null) return 0;
    // Include nested subfolders: "Забрать папку в офлайн" must cover the
    // whole subtree, not only direct children.
    final allFolders = await (db.select(db.archiveFolders).get());
    final ids = <String>{folderId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final f in allFolders) {
        if (f.parentId != null && ids.contains(f.parentId) && ids.add(f.id)) {
          changed = true;
        }
      }
    }
    for (final id in ids) {
      await (db.update(db.archiveFolders)..where((t) => t.id.equals(id))).write(
        ArchiveFoldersCompanion(
          isPinnedOffline: d.Value(pinned ? 1 : 0),
          hlcUpdatedAt: d.Value(repo.clock.tick()),
          originDeviceId: d.Value(repo.deviceId),
        ),
      );
      await repo.logSyncChange(
        'archive_folder',
        id,
        table: 'archive_folders',
        pk: ['id'],
        pkValues: [id],
      );
    }
    final docs = await (db.select(
      db.documents,
    )..where((t) => t.folderId.isIn(ids) & t.isDeleted.equals(0))).get();
    var count = 0;
    for (final doc in docs) {
      await repo.patchDocument(
        doc.id,
        DocumentsCompanion(isPinnedOffline: d.Value(pinned ? 1 : 0)),
        auditEvent: 'offline_pin_changed',
        auditPayload: {'folder_id': folderId, 'is_pinned_offline': pinned},
      );
      count++;
    }
    return count;
  }

  /// LRU eviction over cached originals. Never deletes:
  /// * attachments/documents/folders pinned offline or Legal Hold;
  /// * any blob shared with an unsynced (`synced_to_primary = 0`) attachment;
  /// * files larger than budget only after older eligible files were removed.
  Future<int> evictColdCache({required int maxCacheBytes}) async {
    final limit = maxCacheBytes < 0 ? 0 : maxCacheBytes;
    final atts = await (db.select(
      db.attachments,
    )..where((t) => t.isDeleted.equals(0) & t.isCachedLocally.equals(1))).get();
    final byBlob = <String, List<Attachment>>{};
    for (final att in atts) {
      if (!repo.blobs.exists(att.blobUuid)) continue;
      byBlob.putIfAbsent(att.blobUuid, () => []).add(att);
    }
    final groups =
        <({String blobUuid, List<Attachment> rows, int size, int oldest})>[];
    var total = 0;
    for (final entry in byBlob.entries) {
      final file = repo.blobs.blobFile(entry.key);
      final size = file.existsSync() ? file.lengthSync() : 0;
      total += size;
      var eligible = true;
      var oldest = _nowMs();
      for (final att in entry.value) {
        if (att.syncedToPrimary == 0 || await _isPinned(att)) {
          eligible = false;
          break;
        }
        final accessed = att.lastAccessedAt ?? att.createdAt;
        if (accessed < oldest) oldest = accessed;
      }
      if (!eligible) continue;
      groups.add((
        blobUuid: entry.key,
        rows: entry.value,
        size: size,
        oldest: oldest,
      ));
    }
    groups.sort((a, b) => a.oldest.compareTo(b.oldest));
    var evicted = 0;
    for (final g in groups) {
      if (total <= limit) break;
      try {
        final f = repo.blobs.blobFile(g.blobUuid);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {
        continue;
      }
      for (final att in g.rows) {
        await _patchAttachment(
          att.id,
          isCachedLocally: false,
          localState: 'missing',
        );
        evicted++;
      }
      total -= g.size;
    }
    return evicted;
  }

  /// Frees space from locally scanned files only after the primary vault
  /// acknowledged them by SHA-256 (`synced_to_primary = 1`) and after
  /// [keepLocalDuration] since last access. OCR text remains in the DB.
  Future<int> offloadSyncedScans({required Duration keepLocalDuration}) async {
    final cutoff = _nowMs() - keepLocalDuration.inMilliseconds;
    final atts =
        await (db.select(db.attachments)..where(
              (t) =>
                  t.isDeleted.equals(0) &
                  t.isCachedLocally.equals(1) &
                  t.syncedToPrimary.equals(1),
            ))
            .get();
    final grouped = <String, List<Attachment>>{};
    for (final att in atts) {
      if (!repo.blobs.exists(att.blobUuid)) continue;
      final ts = att.lastAccessedAt ?? att.createdAt;
      if (ts > cutoff) continue;
      grouped.putIfAbsent(att.blobUuid, () => []).add(att);
    }
    var offloaded = 0;
    for (final entry in grouped.entries) {
      var eligible = true;
      final allRefs =
          await (db.select(db.attachments)..where(
                (t) => t.blobUuid.equals(entry.key) & t.isDeleted.equals(0),
              ))
              .get();
      for (final ref in allRefs) {
        if (ref.syncedToPrimary == 0 || await _isPinned(ref)) {
          eligible = false;
          break;
        }
      }
      if (!eligible) continue;
      try {
        final f = repo.blobs.blobFile(entry.key);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {
        continue;
      }
      for (final att in allRefs) {
        await _patchAttachment(
          att.id,
          isCachedLocally: false,
          localState: 'missing',
        );
        offloaded++;
      }
    }
    return offloaded;
  }
}
