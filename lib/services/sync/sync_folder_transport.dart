import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:path/path.dart' as p;

import '../../core/crypto/blob_store.dart';
import '../../core/crypto/crypto_service.dart';
import '../../core/database/app_database.dart';
import '../../core/sync/sync_merge_engine.dart';
import '../../core/utils/safe_log.dart';
import '../../data/document_repository.dart';
import 'sync_client.dart' show SyncProgress, downloadPolicyFilter;
import 'sync_remote_store.dart';

export 'sync_remote_store.dart' show SyncFolderException;

class SyncFolderResult {
  const SyncFolderResult({
    required this.pushedEntries,
    required this.pulledEntries,
    required this.appliedEntries,
    required this.conflicts,
    required this.blobsUploaded,
    required this.blobsDownloaded,
    required this.blobsFailed,
    required this.finishedAt,
    this.warning,
  });

  final int pushedEntries;
  final int pulledEntries;
  final int appliedEntries;
  final int conflicts;
  final int blobsUploaded;
  final int blobsDownloaded;
  final int blobsFailed;
  final DateTime finishedAt;
  final String? warning;
}

class DeltaImportResult {
  const DeltaImportResult({
    required this.total,
    required this.applied,
    required this.conflicts,
    required this.skipped,
  });
  final int total;
  final int applied;
  final int conflicts;
  final int skipped;
}

/// Encrypted folder transport ("Encrypted Sync Folder"): a local folder shared
/// through Syncthing / NAS / Yandex.Disk / Google Drive. Only ciphertext is
/// ever written there:
///
/// * `deltas/<device_id>/<hlc>.drdelta` — AES-256-GCM batch of `sync_changelog`
///   keyed with `sync_key = HKDF(DEK, "sync")`;
/// * `blobs/<blob_uuid>.enc` — already encrypted DRB1 attachments;
/// * `vault_manifest.json` — only `vault_id`, `vault_kcv`, schema version.
///
/// The same envelope format is used by the offline `.drsync` archive.
class SyncFolderTransport {
  SyncFolderTransport({
    required this.repo,
    required this.syncKey,
    required this.vaultId,
    required this.vaultKcv,
    required this.deviceName,
    this.isPaused,
  });

  final VaultRepository repo;
  final Uint8List syncKey;
  final String vaultId;
  final String vaultKcv;
  final String deviceName;

  /// Optional pause while a priority-0 on-demand download is active.
  final bool Function()? isPaused;

  Future<void> _waitIfPaused() async {
    final cb = isPaused;
    if (cb == null) return;
    while (cb()) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  static const int schemaVersion = 5;
  static const int batchSize = 200;
  static const int _appliedCap = 600;

  CryptoService get _crypto => repo.crypto;

  List<int> get _aad => utf8.encode('drdelta:$vaultId');

  /// Folder-safe representation of an HLC batch id (`:` is illegal on NTFS).
  static String hlcFileStem(String hlc) =>
      hlc.replaceAll(':', '-').replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

  File get _stateFile {
    final vaultDir = repo.blobs.blobsDir.parent;
    return File(p.join(vaultDir.path, 'transport_state.json'));
  }

  Future<Map<String, dynamic>> _loadState() async {
    try {
      final f = _stateFile;
      if (f.existsSync()) {
        final decoded = jsonDecode(await f.readAsString());
        if (decoded is Map) return decoded.cast<String, dynamic>();
      }
    } catch (_) {}
    return <String, dynamic>{'folders': <String, dynamic>{}};
  }

  Future<void> _saveState(Map<String, dynamic> state) async {
    try {
      final f = _stateFile;
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(state), flush: true);
      if (f.existsSync()) await f.delete();
      await tmp.rename(f.path);
    } catch (e) {
      SafeLog.warn(
        'Transport state save failed: ${e.runtimeType}',
        name: 'sync',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Envelope encoding / decoding (deltas and .drsync)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _rowToEntry(Map<String, dynamic> row) {
    Object? payload;
    try {
      payload = jsonDecode((row['payload_json'] ?? '{}').toString());
    } catch (_) {
      payload = const <String, dynamic>{};
    }
    return {
      'hlc_ts': row['hlc_ts'].toString(),
      'entity_type': row['entity_type'].toString(),
      'entity_id': row['entity_id'].toString(),
      'operation': row['operation'].toString(),
      'payload': payload is Map
          ? Map<String, dynamic>.from(payload)
          : <String, dynamic>{},
      'origin_device_id': row['origin_device_id'].toString(),
    };
  }

  Future<List<ChangelogEntry>> _collectEntries(
    String sinceHlc, {
    String? originDeviceId,
    int limit = batchSize,
  }) async {
    final rows = await repo.db
        .customSelect(
          originDeviceId == null
              ? 'SELECT * FROM sync_changelog WHERE hlc_ts > ? ORDER BY hlc_ts ASC LIMIT $limit'
              : 'SELECT * FROM sync_changelog WHERE hlc_ts > ? AND origin_device_id = ? ORDER BY hlc_ts ASC LIMIT $limit',
          variables: [
            d.Variable(sinceHlc),
            if (originDeviceId != null) d.Variable(originDeviceId),
          ],
        )
        .get();
    final out = <ChangelogEntry>[];
    for (final r in rows) {
      try {
        out.add(ChangelogEntry.fromJson(_rowToEntry(r.data)));
      } catch (_) {}
    }
    return out;
  }

  Future<Uint8List> _encodeEnvelope(
    List<ChangelogEntry> entries, {
    String? kind,
  }) async {
    final body = utf8.encode(
      jsonEncode({
        'v': 1,
        'kind': kind ?? 'delta',
        'vault_id': vaultId,
        'device_id': repo.deviceId,
        'device_name': deviceName,
        'entries': entries.map((e) => e.toJson()).toList(),
      }),
    );
    return _crypto.encryptBytes(Uint8List.fromList(body), syncKey, aad: _aad);
  }

  Future<({List<ChangelogEntry> entries, String deviceId, String deviceName})>
  _decodeEnvelopeBytes(Uint8List encrypted) async {
    Uint8List clear;
    try {
      clear = await _crypto.decryptBytes(encrypted, syncKey, aad: _aad);
    } on CryptoException {
      throw const SyncFolderException(
        'Не удалось расшифровать пакет изменений: файл повреждён или из другого хранилища.',
      );
    }
    final map = (jsonDecode(utf8.decode(clear)) as Map).cast<String, dynamic>();
    if ((map['vault_id'] ?? '') != vaultId) {
      throw const SyncFolderException(
        'Пакет относится к другому хранилищу (vault_id не совпадает).',
      );
    }
    final raw = (map['entries'] as List?) ?? const [];
    final entries = <ChangelogEntry>[];
    for (final e in raw) {
      try {
        entries.add(
          ChangelogEntry.fromJson((e as Map).cast<String, dynamic>()),
        );
      } catch (_) {}
    }
    return (
      entries: entries,
      deviceId: (map['device_id'] ?? '').toString(),
      deviceName: (map['device_name'] ?? 'Синхронизируемое устройство')
          .toString(),
    );
  }

  // ---------------------------------------------------------------------------
  // Folder sync
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _storeState(
    Map<String, dynamic> state,
    String key,
  ) async {
    final folders =
        (state['folders'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    state['folders'] = folders;
    if (folders[key] is! Map)
      folders[key] = <String, dynamic>{'published': '', 'applied': <String>[]};
    return (folders[key] as Map).cast<String, dynamic>();
  }

  Future<void> _ensureManifest(SyncRemoteStore store) async {
    Map<String, dynamic> manifest = {
      'format': 1,
      'vault_id': vaultId,
      'vault_kcv': vaultKcv,
      'schema_version': schemaVersion,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'devices': <String, dynamic>{},
    };
    final existingText = await store.readText('vault_manifest.json');
    if (existingText != null) {
      try {
        final existing = (jsonDecode(existingText) as Map)
            .cast<String, dynamic>();
        if ((existing['vault_id'] ?? '') != vaultId ||
            (existing['vault_kcv'] ?? '') != vaultKcv) {
          throw const SyncFolderException(
            'Папка синхронизации уже привязана к другому хранилищу. Укажите отдельную папку.',
          );
        }
        manifest = existing;
      } on SyncFolderException {
        rethrow;
      } catch (_) {
        // Corrupt manifest — overwrite with ours below.
      }
    }
    manifest['format'] = 1;
    manifest['vault_id'] = vaultId;
    manifest['vault_kcv'] = vaultKcv;
    manifest['schema_version'] = schemaVersion;
    manifest['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    final devices = ((manifest['devices'] as Map?) ?? const {})
        .cast<String, dynamic>();
    devices[repo.deviceId] = {
      'device_name': deviceName,
      'platform': Platform.operatingSystem,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    manifest['devices'] = devices;
    await store.putBytes(
      'vault_manifest.json',
      Uint8List.fromList(utf8.encode(jsonEncode(manifest))),
    );
  }

  /// Synchronises through a local shared folder (Syncthing / NAS / cloud
  /// drive). Only encrypted deltas, blobs and a non-sensitive manifest are
  /// written.
  Future<SyncFolderResult> syncFolder(
    Directory folder, {
    void Function(SyncProgress progress)? onProgress,
    String downloadPolicy = 'hybrid',
  }) {
    return syncStore(
      LocalDirSyncStore(folder),
      onProgress: onProgress,
      downloadPolicy: downloadPolicy,
    );
  }

  /// Synchronises through any [SyncRemoteStore] (local folder or WebDAV).
  /// The protocol is identical for every store: publish local deltas and
  /// encrypted blobs, pull and merge remote deltas, then download blobs
  /// allowed by [downloadPolicy].
  Future<SyncFolderResult> syncStore(
    SyncRemoteStore store, {
    void Function(SyncProgress progress)? onProgress,
    String downloadPolicy = 'hybrid',
  }) async {
    try {
      onProgress?.call(const SyncProgress(0.05, 'Подготовка синхронизации'));
      await store.prepare(repo.deviceId);
      await _ensureManifest(store);

      final state = await _loadState();
      final fstate = await _storeState(state, store.stateKey);

      // 1) Publish local deltas newer than the published cursor.
      var publishedCursor = (fstate['published'] ?? '').toString();
      var pushed = 0;
      var batches = 0;
      while (true) {
        await _waitIfPaused();
        final entries = await _collectEntries(
          publishedCursor,
          originDeviceId: repo.deviceId,
        );
        if (entries.isEmpty) break;
        final bytes = await _encodeEnvelope(entries);
        final stem = hlcFileStem(entries.last.hlcTs);
        final target = 'deltas/${repo.deviceId}/$stem.drdelta';
        await store.putBytes(target, bytes);
        pushed += entries.length;
        batches++;
        publishedCursor = entries.last.hlcTs;
        onProgress?.call(
          SyncProgress(
            0.15 + (batches % 5) * 0.01,
            'Публикация изменений: $pushed',
          ),
        );
        if (entries.length < batchSize) break;
      }
      fstate['published'] = publishedCursor;

      // 2) Publish encrypted blobs that are missing in the store.
      final atts = await repo.db.select(repo.db.attachments).get();
      var blobsUploaded = 0;
      for (final att in atts) {
        await _waitIfPaused();
        if (att.isDeleted != 0) continue;
        final ids = <String>[
          if (repo.blobs.isValidBlobId(att.blobUuid)) att.blobUuid,
          if (repo.blobs.isValidBlobId(att.thumbBlobUuid ?? ''))
            att.thumbBlobUuid!,
        ];
        for (final id in ids) {
          final src = repo.blobs.blobFile(id);
          if (!src.existsSync()) continue;
          final rel = 'blobs/$id.enc';
          if (await store.exists(rel)) {
            if (id == att.blobUuid) {
              await repo.db.customStatement(
                "UPDATE attachments SET synced_to_primary = 1, is_cached_locally = 1, local_state = 'available' WHERE blob_uuid = ?",
                [id],
              );
            }
            continue;
          }
          try {
            await store.putFile(rel, src);
            blobsUploaded++;
            if (id == att.blobUuid) {
              await repo.db.customStatement(
                "UPDATE attachments SET synced_to_primary = 1, is_cached_locally = 1, local_state = 'available' WHERE blob_uuid = ?",
                [id],
              );
            }
          } catch (e) {
            SafeLog.warn(
              'Sync folder blob publish failed: ${e.runtimeType}',
              name: 'sync',
            );
          }
        }
      }

      // 3) Pull remote deltas from other devices.
      final applied = ((fstate['applied'] as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();
      final engine = SyncMergeEngine();
      var pulled = 0;
      var appliedCount = 0;
      var conflicts = 0;
      final deltaFiles = await store.listDeltaFiles(repo.deviceId);
      for (var i = 0; i < deltaFiles.length; i++) {
        await _waitIfPaused();
        final rel = deltaFiles[i];
        if (applied.contains(rel)) continue;
        try {
          final bytes = await store.readBytes(rel);
          if (bytes == null) {
            SafeLog.warn(
              'Sync delta could not be read; retrying next time',
              name: 'sync',
            );
            continue;
          }
          final decoded = await _decodeEnvelopeBytes(bytes);
          if (decoded.entries.isNotEmpty) {
            final result = await repo.db.transaction(
              () => engine.applyEntries(
                repo.db,
                decoded.entries,
                localDeviceId: repo.deviceId,
                remoteDeviceName: decoded.deviceName,
                clock: repo.clock,
              ),
            );
            appliedCount += result.appliedCount;
            conflicts += result.conflictCount;
            pulled += decoded.entries.length;
          }
          applied.add(rel);
        } on SyncFolderException catch (e) {
          SafeLog.warn('Sync folder delta skipped: ${e.message}', name: 'sync');
        } catch (e) {
          SafeLog.warn(
            'Sync folder delta failed: ${e.runtimeType}',
            name: 'sync',
          );
        }
        onProgress?.call(
          SyncProgress(
            0.3 + 0.25 * (i + 1) / deltaFiles.length,
            'Импорт изменений: $pulled',
          ),
        );
      }
      if (applied.length > _appliedCap) {
        fstate['applied'] = applied.toList().sublist(
          applied.length - _appliedCap,
        );
      } else {
        fstate['applied'] = applied.toList();
      }

      // 4) Pull blobs that are not available locally yet. The download policy
      // (full / hybrid / on_demand) decides which missing blobs are fetched
      // automatically; the rest stay remote-only until opened (On-Demand).
      var blobsDownloaded = 0;
      var blobsFailed = 0;
      final allowBlob = await downloadPolicyFilter(repo, downloadPolicy);
      // Re-read attachments: step 3 may have just merged remote attachment rows
      // whose blobs must be pulled in this same pass.
      final pullAtts = await repo.db.select(repo.db.attachments).get();
      if (!repo.blobs.blobsDir.existsSync())
        repo.blobs.blobsDir.createSync(recursive: true);
      for (final att in pullAtts) {
        await _waitIfPaused();
        if (att.isDeleted != 0) continue;
        if (!repo.blobs.isValidBlobId(att.blobUuid)) continue;
        final thumb = (att.thumbBlobUuid ?? '').trim();
        if (repo.blobs.isValidBlobId(thumb) && !repo.blobs.exists(thumb)) {
          try {
            final thumbBytes = await store.readBytes('blobs/$thumb.enc');
            if (thumbBytes != null && thumbBytes.length >= 21) {
              // Verify DRB1 + AEAD before installing a thumbnail.
              final thumbPlain = await repo.blobs.decryptRawBytes(
                thumbBytes,
                thumb,
                repo.dek,
              );
              thumbPlain.fillRange(0, thumbPlain.length, 0);
              final thumbDst = repo.blobs.blobFile(thumb);
              final thumbTmp = File('${thumbDst.path}.part');
              try {
                await thumbTmp.writeAsBytes(thumbBytes, flush: true);
                if (thumbDst.existsSync()) await thumbDst.delete();
                await thumbTmp.rename(thumbDst.path);
              } finally {
                try {
                  if (thumbTmp.existsSync()) await thumbTmp.delete();
                } catch (_) {}
              }
            }
          } catch (e) {
            SafeLog.warn(
              'Sync folder thumbnail pull failed: ${e.runtimeType}',
              name: 'sync',
            );
          }
        }
        final dst = repo.blobs.blobFile(att.blobUuid);
        if (dst.existsSync() && att.localState == 'available') {
          if (att.isCachedLocally != 1) {
            await (repo.db.update(repo.db.attachments)
                  ..where((t) => t.id.equals(att.id)))
                .write(const AttachmentsCompanion(isCachedLocally: d.Value(1)));
          }
          continue;
        }
        if (!dst.existsSync() && !allowBlob(att.blobUuid)) {
          if (att.localState != 'missing' || att.isCachedLocally != 0) {
            await (repo.db.update(
              repo.db.attachments,
            )..where((t) => t.id.equals(att.id))).write(
              const AttachmentsCompanion(
                localState: d.Value('missing'),
                isCachedLocally: d.Value(0),
              ),
            );
          }
          continue;
        }
        try {
          final bytes = await store.readBytes('blobs/${att.blobUuid}.enc');
          if (bytes == null) {
            blobsFailed++;
            continue;
          }
          if (bytes.length < 21 ||
              bytes[0] != 0x44 ||
              bytes[1] != 0x52 ||
              bytes[2] != 0x42 ||
              bytes[3] != 0x31) {
            blobsFailed++;
            continue;
          }
          // Verify before publishing into the final `.enc` path.
          final plain = await repo.blobs.decryptRawBytes(
            bytes,
            att.blobUuid,
            repo.dek,
            expectedSha256: att.sha256Hash,
          );
          plain.fillRange(0, plain.length, 0);
          final tmp = File('${dst.path}.part');
          try {
            await tmp.writeAsBytes(bytes, flush: true);
            if (dst.existsSync()) await dst.delete();
            await tmp.rename(dst.path);
          } finally {
            try {
              if (tmp.existsSync()) await tmp.delete();
            } catch (_) {}
          }
          await (repo.db.update(
            repo.db.attachments,
          )..where((t) => t.id.equals(att.id))).write(
            const AttachmentsCompanion(
              localState: d.Value('available'),
              isCachedLocally: d.Value(1),
              syncedToPrimary: d.Value(1),
            ),
          );
          blobsDownloaded++;
        } on BlobIntegrityException {
          blobsFailed++;
          try {
            if (dst.existsSync()) await dst.delete();
          } catch (_) {}
        } catch (e) {
          blobsFailed++;
          SafeLog.warn(
            'Sync folder blob pull failed: ${e.runtimeType}',
            name: 'sync',
          );
        }
      }

      await _saveState(state);
      if (pulled > 0) {
        try {
          await repo.db.rebuildFts();
        } catch (_) {}
        repo.notifyExternalChange();
      }
      onProgress?.call(
        const SyncProgress(1.0, 'Синхронизация папки завершена'),
      );
      return SyncFolderResult(
        pushedEntries: pushed,
        pulledEntries: pulled,
        appliedEntries: appliedCount,
        conflicts: conflicts,
        blobsUploaded: blobsUploaded,
        blobsDownloaded: blobsDownloaded,
        blobsFailed: blobsFailed,
        finishedAt: DateTime.now(),
        warning: blobsFailed > 0
            ? 'Не удалось перенести файлов: $blobsFailed.'
            : null,
      );
    } on SyncFolderException {
      rethrow;
    } on FileSystemException catch (e) {
      throw SyncFolderException(
        'Нет доступа к папке синхронизации: ${e.message}',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Offline .drsync delta archive (USB / manual exchange)
  // ---------------------------------------------------------------------------

  /// Exports every changelog entry newer than [sinceHlc] (or newer than the
  /// previous export cursor when omitted) into an encrypted `.drsync` file.
  Future<File> exportDeltaArchive(File target, {String? sinceHlc}) async {
    final state = await _loadState();
    final drsync = ((state['drsync'] as Map?) ?? const {})
        .cast<String, dynamic>();
    final cursor = sinceHlc ?? (drsync['last_export'] ?? '').toString();
    final entries = <ChangelogEntry>[];
    var c = cursor;
    while (true) {
      await _waitIfPaused();
      final batch = await _collectEntries(c, limit: batchSize);
      if (batch.isEmpty) break;
      entries.addAll(batch);
      c = batch.last.hlcTs;
      if (batch.length < batchSize) break;
    }
    final bytes = await _encodeEnvelope(entries, kind: 'drsync');
    if (target.parent.existsSync() == false)
      target.parent.createSync(recursive: true);
    await target.writeAsBytes(bytes, flush: true);
    if (entries.isNotEmpty) {
      state['drsync'] = {
        'last_export': c,
        'last_export_at': DateTime.now().millisecondsSinceEpoch,
      };
      await _saveState(state);
    }
    return target;
  }

  /// Imports an encrypted `.drsync` archive produced by another device.
  Future<DeltaImportResult> importDeltaArchive(File source) async {
    await _waitIfPaused();
    final decoded = await _decodeEnvelopeBytes(await source.readAsBytes());
    if (decoded.entries.isEmpty) {
      return const DeltaImportResult(
        total: 0,
        applied: 0,
        conflicts: 0,
        skipped: 0,
      );
    }
    final engine = SyncMergeEngine();
    final result = await repo.db.transaction(
      () => engine.applyEntries(
        repo.db,
        decoded.entries,
        localDeviceId: repo.deviceId,
        remoteDeviceName: decoded.deviceName,
        clock: repo.clock,
      ),
    );
    try {
      await repo.db.rebuildFts();
    } catch (_) {}
    repo.notifyExternalChange();
    return DeltaImportResult(
      total: decoded.entries.length,
      applied: result.appliedCount,
      conflicts: result.conflictCount,
      skipped: decoded.entries.length - result.appliedCount,
    );
  }
}
