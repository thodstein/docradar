import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/core/archive/auto_router/auto_router_engine.dart';
import 'package:docradar/core/archive/auto_router/local_classifier.dart';
import 'package:docradar/core/archive/auto_router/text_tokenizer.dart';
import 'package:docradar/core/archive/bulk_import_service.dart';
import 'package:docradar/core/archive/deduplication_service.dart';
import 'package:docradar/core/archive/thumbnail_generator.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/sync/sync_merge_engine.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/archive_repository.dart';
import 'package:docradar/features/archive/data/routing_repository.dart';
import 'package:docradar/features/archive/domain/bulk_import_state.dart';
import 'package:docradar/features/archive/domain/smart_folder_query.dart';
import 'package:drift/drift.dart' as d;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../support/repo_harness.dart';

String _folderPath(List<ArchiveFolder> all, String? id) {
  if (id == null) return '';
  final byId = {for (final f in all) f.id: f};
  final names = <String>[];
  final seen = <String>{};
  var cur = byId[id];
  while (cur != null && seen.add(cur.id)) {
    names.insert(0, cur.name);
    cur = cur.parentId == null ? null : byId[cur.parentId];
  }
  return names.join(' / ');
}

Future<RoutingRepository> _routing(TestRepo t, ArchiveRepository arch) async =>
    RoutingRepository(repo: t.repo, archive: arch);

Future<String> _importAllPresets(TestRepo t, ArchiveRepository arch) async {
  final routing = await _routing(t, arch);
  final res = await routing.importPresets();
  expect(res.foldersCreated, greaterThan(0));
  expect(res.rulesImported, greaterThan(0));
  expect(res.termsImported, greaterThan(0));
  return res.summary;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('A1 schema, folders, lifecycle and Legal Hold', () {
    test(
      'schema v5 exposes archive tables, columns and FTS inventory fields',
      () async {
        final t = await openTestRepo(name: 'archive_schema');
        addTearDown(t.dispose);
        expect(t.db.schemaVersion, 5);

        final tables =
            (await t.db
                    .customSelect(
                      "SELECT name FROM sqlite_master WHERE type='table'",
                    )
                    .get())
                .map((r) => r.data['name'].toString())
                .toSet();
        for (final name in const [
          'archive_folders',
          'smart_folders',
          'routing_rules',
          'folder_classifier_terms',
          'routing_batches',
          'web_sessions',
        ]) {
          expect(tables, contains(name), reason: 'missing table $name');
        }
        final docCols =
            (await t.db.customSelect('PRAGMA table_info(documents)').get())
                .map((r) => r.data['name'].toString())
                .toSet();
        for (final col in const [
          'folder_id',
          'is_archived',
          'archived_at',
          'physical_status',
          'physical_location',
          'inventory_code',
          'retention_until',
          'is_locked',
          'is_pinned_offline',
          'auto_routed_rule_id',
          'routing_confidence',
          'routing_confirmed',
          'cost_amount',
          'cost_currency',
        ]) {
          expect(docCols, contains(col), reason: 'documents.$col missing');
        }
        final attCols =
            (await t.db.customSelect('PRAGMA table_info(attachments)').get())
                .map((r) => r.data['name'].toString())
                .toSet();
        for (final col in const [
          'thumb_blob_uuid',
          'thumb_nonce_b64',
          'is_cached_locally',
          'synced_to_primary',
          'last_accessed_at',
          'parent_attachment_id',
        ]) {
          expect(attCols, contains(col), reason: 'attachments.$col missing');
        }
        final pairCols =
            (await t.db.customSelect('PRAGMA table_info(paired_devices)').get())
                .map((r) => r.data['name'].toString())
                .toSet();
        for (final col in const [
          'device_role',
          'vpn_host',
          'vpn_port',
          'fallback_mirror_enabled',
          'mac_address',
        ]) {
          expect(pairCols, contains(col));
        }
        final ftsCols =
            (await t.db.customSelect('PRAGMA table_info(search_fts)').get())
                .map((r) => r.data['name'].toString())
                .toSet();
        expect(
          ftsCols,
          containsAll(['inventory_code', 'physical_location', 'ocr_text']),
        );
      },
    );

    test(
      'v3→v4 migration keeps fallback mirror enabled for existing PCs',
      () async {
        final dir = Directory.systemTemp.createTempSync('docradar_migrate_v4_');
        addTearDown(() {
          try {
            if (dir.existsSync()) dir.deleteSync(recursive: true);
          } catch (_) {}
        });
        final file = File(p.join(dir.path, 'legacy.db'));
        var db = AppDatabase(NativeDatabase(file));
        await db.customSelect('SELECT 1').get();
        await db
            .into(db.pairedDevices)
            .insert(
              PairedDevicesCompanion.insert(
                deviceId: 'pc-legacy',
                deviceName: 'PC',
                platform: 'windows',
                certFingerprintSha256: 'aa' * 32,
                deviceRole: const d.Value('primary_vault'),
                fallbackMirrorEnabled: const d.Value(0),
                createdAt: 1,
              ),
            );
        await db
            .into(db.pairedDevices)
            .insert(
              PairedDevicesCompanion.insert(
                deviceId: 'phone-legacy',
                deviceName: 'Phone',
                platform: 'android',
                certFingerprintSha256: 'bb' * 32,
                deviceRole: const d.Value('on_demand_client'),
                fallbackMirrorEnabled: const d.Value(0),
                createdAt: 1,
              ),
            );
        await db.customStatement('PRAGMA user_version = 3');
        await db.close();
        db = AppDatabase(NativeDatabase(file));
        final rows = await (db.select(
          db.pairedDevices,
        )..orderBy([(t) => d.OrderingTerm.asc(t.deviceId)])).get();
        expect(rows.length, 2);
        expect(
          rows
              .firstWhere((r) => r.deviceId == 'pc-legacy')
              .fallbackMirrorEnabled,
          1,
        );
        expect(
          rows
              .firstWhere((r) => r.deviceId == 'phone-legacy')
              .fallbackMirrorEnabled,
          0,
        );
        await db.close();
      },
    );

    test(
      'upgrade from v1/v2 rebuilds archive tables, columns and indexes',
      () async {
        for (final legacyVersion in const [1, 2]) {
          final dir = Directory.systemTemp.createTempSync(
            'docradar_migrate_v${legacyVersion}_',
          );
          addTearDown(() {
            try {
              if (dir.existsSync()) dir.deleteSync(recursive: true);
            } catch (_) {}
          });
          final file = File(p.join(dir.path, 'legacy_$legacyVersion.db'));
          var db = AppDatabase(NativeDatabase(file));
          await db.customSelect('SELECT 1').get();
          await db
              .into(db.pairedDevices)
              .insert(
                PairedDevicesCompanion.insert(
                  deviceId: 'pc-old',
                  deviceName: 'Old PC',
                  platform: 'windows',
                  certFingerprintSha256: 'cc' * 32,
                  createdAt: 1,
                ),
              );
          await db.customStatement('PRAGMA foreign_keys = OFF');
          await db.customStatement('DROP INDEX IF EXISTS idx_docs_folder');
          for (final table in const [
            'routing_batches',
            'folder_classifier_terms',
            'routing_rules',
            'smart_folders',
            'archive_folders',
          ]) {
            await db.customStatement('DROP TABLE IF EXISTS $table');
          }
          for (final col in const [
            'folder_id',
            'is_archived',
            'archived_at',
            'physical_status',
            'inventory_code',
            'retention_until',
            'is_locked',
            'is_pinned_offline',
            'auto_routed_rule_id',
            'routing_confidence',
            'routing_confirmed',
          ]) {
            await db.customStatement('ALTER TABLE documents DROP COLUMN $col');
          }
          for (final col in const [
            'thumb_nonce_b64',
            'is_cached_locally',
            'synced_to_primary',
            'last_accessed_at',
          ]) {
            await db.customStatement(
              'ALTER TABLE attachments DROP COLUMN $col',
            );
          }
          for (final col in const [
            'device_role',
            'vpn_host',
            'vpn_port',
            'fallback_mirror_enabled',
          ]) {
            await db.customStatement(
              'ALTER TABLE paired_devices DROP COLUMN $col',
            );
          }
          if (legacyVersion == 1) {
            for (final idx in const [
              'idx_docs_workspace_due',
              'idx_docs_inbox',
              'idx_docs_number_issue',
              'idx_docs_custody',
              'idx_items_doc',
              'idx_att_doc',
              'idx_att_ocr',
              'idx_att_sha256',
              'idx_dossier_req',
              'idx_changelog_hlc',
            ]) {
              await db.customStatement('DROP INDEX IF EXISTS $idx');
            }
          }
          await db.customStatement('DROP TABLE IF EXISTS search_fts');
          await db.customStatement('PRAGMA user_version = $legacyVersion');
          await db.close();

          db = AppDatabase(NativeDatabase(file));
          final tables =
              (await db
                      .customSelect(
                        "SELECT name FROM sqlite_master WHERE type = 'table'",
                      )
                      .get())
                  .map((r) => r.data['name'].toString())
                  .toSet();
          for (final table in const [
            'archive_folders',
            'smart_folders',
            'routing_rules',
            'folder_classifier_terms',
            'routing_batches',
            'search_fts',
          ]) {
            expect(
              tables,
              contains(table),
              reason: 'v$legacyVersion -> v4 missing $table',
            );
          }
          final docCols =
              (await db.customSelect('PRAGMA table_info(documents)').get())
                  .map((r) => r.data['name'].toString())
                  .toSet();
          expect(
            docCols,
            containsAll(['folder_id', 'is_archived', 'is_locked']),
          );
          final indexes =
              (await db
                      .customSelect(
                        "SELECT name FROM sqlite_master WHERE type = 'index'",
                      )
                      .get())
                  .map((r) => r.data['name'].toString())
                  .toSet();
          expect(indexes, contains('idx_docs_folder'));
          expect(indexes, contains('idx_archive_folders_parent'));
          final pc = await db.select(db.pairedDevices).getSingle();
          expect(pc.deviceRole, 'primary_vault');
          expect(pc.fallbackMirrorEnabled, 1);
          final ftsCount = await db
              .customSelect('SELECT count(*) AS c FROM search_fts')
              .getSingle();
          expect(ftsCount.data['c'], 0);
          await db.close();
        }
      },
    );

    test(
      'folder tree prevents cycles, cascades delete with reparenting',
      () async {
        final t = await openTestRepo(name: 'archive_folders');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final a = await arch.createFolder(
          name: 'Пожарная безопасность',
          icon: 'local_fire_department',
        );
        final b = await arch.createFolder(name: 'МЧС', parentId: a.id);
        final c = await arch.createFolder(name: '2026', parentId: b.id);

        await expectLater(
          arch.updateFolder(a.id, parentId: c.id),
          throwsA(isA<ArchiveException>()),
        );
        await expectLater(
          arch.updateFolder(a.id, parentId: a.id),
          throwsA(isA<ArchiveException>()),
        );
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Предписание', folderId: null),
        );
        await arch.moveDocumentToFolder(doc.id, c.id, archived: true);
        final archived = await t.repo.loadView(doc.id);
        expect(archived!.isArchived, isTrue);
        expect(archived.doc.isArchived, 1);
        expect(archived.doc.archivedAt, isNotNull);
        expect(archived.doc.statusOverride, 'archived');

        // Deleting a non-empty parent without recursive fails.
        await expectLater(
          arch.deleteFolder(a.id),
          throwsA(isA<ArchiveException>()),
        );
        await arch.deleteFolder(a.id, recursive: true);
        final remaining = await arch.allFolders();
        expect(
          remaining.where((f) => f.id == a.id || f.id == b.id || f.id == c.id),
          isEmpty,
        );
        // The document was re-parented to the root, not deleted.
        final after = await t.repo.loadView(doc.id);
        expect(after!.doc.folderId, isNull);

        // Archive path helper & search of nested tree.
        final d1 = await arch.createFolder(name: 'A');
        final d2 = await arch.createFolder(name: 'B', parentId: d1.id);
        final tree = await arch.tree();
        expect(tree.pathOf(d2.id), 'A / B');
        expect(await arch.ensureFolderPath(['A', 'B', 'C']), isNotNull);
      },
    );

    test('Legal Hold blocks delete and attachment mutations; archive on new version', () async {
      final t = await openTestRepo(name: 'archive_hold');
      addTearDown(t.dispose);
      final arch = ArchiveRepository(repo: t.repo);
      final folder = await arch.createFolder(name: 'Договоры');
      final doc = await t.repo.createDocument(
        DocumentDraft(
          title: 'Договор поставки',
          folderId: folder.id,
          dueDate: DateTime(2027, 1, 1),
        ),
      );
      final attached = await t.repo.addAttachmentBytes(
        doc.id,
        Uint8List.fromList(utf8.encode('contract body')),
        filename: 'contract.txt',
      );
      expect(attached.attachment, isNotNull);
      final att = attached.attachment!;

      // New version archives the previous one in the same folder.
      final next = await t.repo.createNewVersion(
        doc.id,
        newIssueDate: DateTime(2027, 2, 1),
        newDueDate: DateTime(2027, 3, 1),
      );
      final previous = await t.repo.loadView(doc.id);
      expect(previous!.doc.isArchived, 1);
      expect(previous.traffic.status.name, 'archived');
      expect(previous.doc.statusOverride, 'archived');
      expect(next.doc.parentVersionId, doc.id);
      expect(next.doc.folderId, folder.id);

      // Shared attachment mutation is blocked as well.
      final nextAtt = await t.repo.addAttachmentBytes(
        next.id,
        Uint8List.fromList(utf8.encode('next version file')),
        filename: 'next.txt',
      );
      final nextAttachment = nextAtt.attachment!;
      await t.repo.setDocumentLegalHold(next.id, true);
      expect(await t.repo.isDocumentLocked(next.id), isTrue);
      await expectLater(t.repo.softDeleteDocument(next.id), throwsStateError);
      await expectLater(t.repo.purgeDocument(next.id), throwsStateError);
      await expectLater(
        t.repo.addAttachmentBytes(
          next.id,
          Uint8List.fromList([1, 2, 3]),
          filename: 'new.bin',
        ),
        throwsStateError,
      );
      await expectLater(
        t.repo.addExistingAttachmentToDocument(next.id, att.id),
        throwsStateError,
      );
      await expectLater(
        t.repo.removeAttachment(nextAttachment.id),
        throwsStateError,
      );
      await expectLater(
        t.repo.setAttachmentRole(nextAttachment.id, 'copy'),
        throwsStateError,
      );
      await t.repo.setDocumentLegalHold(next.id, false);
      expect(await t.repo.isDocumentLocked(next.id), isFalse);
      await t.repo.softDeleteDocument(next.id);
      expect((await t.repo.loadView(next.id))!.doc.isDeleted, 1);
    });

    test(
      'auto-archives closed documents after threshold and respects Legal Hold',
      () async {
        final t = await openTestRepo(name: 'archive_auto');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final done = await t.repo.createDocument(
          const DocumentDraft(title: 'Закрытое предписание'),
        );
        final locked = await t.repo.createDocument(
          const DocumentDraft(title: 'Несгораемое'),
        );
        final active = await t.repo.createDocument(
          const DocumentDraft(title: 'Активное'),
        );
        await t.repo.markDone(done.id);
        await t.repo.markDone(locked.id);
        await t.repo.setDocumentLegalHold(locked.id, true);

        final future = DateTime.now().add(const Duration(days: 30));
        final count = await arch.autoArchiveClosedDocuments(
          afterDays: 14,
          now: future,
        );
        expect(count, 1);
        expect((await t.repo.loadView(done.id))!.isArchived, isTrue);
        expect((await t.repo.loadView(locked.id))!.isArchived, isFalse);
        expect((await t.repo.loadView(active.id))!.isArchived, isFalse);
        // Unarchive returns it to the active Radar.
        await t.repo.unarchiveDocument(done.id);
        final restored = await t.repo.loadView(done.id);
        expect(restored!.doc.isArchived, 0);
        expect(restored.doc.statusOverride, isNull);
      },
    );

    test(
      'sync merges archive folders, smart folders, rules, terms and batches',
      () async {
        final a = await openTestRepo(
          name: 'archive_sync_a',
          deviceId: 'device-a-0001',
        );
        final b = await openTestRepo(
          name: 'archive_sync_b',
          deviceId: 'device-b-0002',
        );
        addTearDown(a.dispose);
        addTearDown(b.dispose);
        final archA = ArchiveRepository(repo: a.repo);
        final routingA = await _routing(a, archA);
        final folder = await archA.createFolder(
          name: 'Транспортная безопасность',
          icon: 'security',
        );
        final sub = await archA.createFolder(
          name: 'Проверки',
          parentId: folder.id,
        );
        final smart = await archA.saveSmartFolder(
          name: 'К утилизации',
          query: const SmartFolderQuery(retentionDueOnly: true),
        );
        final rule = await routingA.saveRule(
          name: 'Ространснадзор',
          priority: 5,
          conditions: {
            'op': 'OR',
            'rules': [
              {
                'field': 'issuer',
                'operator': 'contains',
                'value': 'Ространснадзор',
              },
            ],
          },
          targetPathTemplate: 'Транспортная безопасность / Проверки / {year}',
          actions: {'doc_type': 'prescription', 'retention_years': 5},
        );
        await routingA.setFolderTerms(sub.id, {
          'ространснадзор': 5.0,
          '16-фз': 4.0,
        });
        const batchId = 'batch-sync-1';
        await a.db
            .into(a.db.routingBatches)
            .insert(
              RoutingBatchesCompanion.insert(
                id: batchId,
                description: 'Автосортировка (1 док.)',
                movesJson: jsonEncode([
                  {
                    'doc_id': 'd1',
                    'old_folder_id': null,
                    'to_folder_id': sub.id,
                  },
                ]),
                createdAt: 1000,
                hlcUpdatedAt: a.repo.clock.tick(),
                originDeviceId: a.repo.deviceId,
              ),
            );
        await a.repo.logSyncChange(
          'routing_batch',
          batchId,
          table: 'routing_batches',
          pk: ['id'],
          pkValues: [batchId],
        );

        final logs = await a.db.select(a.db.syncChangelogs).get();
        final entries =
            logs
                .map(
                  (r) => ChangelogEntry(
                    hlcTs: r.hlcTs,
                    entityType: r.entityType,
                    entityId: r.entityId,
                    operation: r.operation,
                    payload: (jsonDecode(r.payloadJson) as Map)
                        .cast<String, dynamic>(),
                    originDeviceId: r.originDeviceId,
                  ),
                )
                .toList()
              ..sort((x, y) => x.hlcTs.compareTo(y.hlcTs));
        final engine = SyncMergeEngine();
        final res = await b.db.transaction(
          () => engine.applyEntries(
            b.db,
            entries,
            localDeviceId: b.repo.deviceId,
          ),
        );
        expect(res.appliedCount, greaterThanOrEqualTo(5));
        expect(res.conflictCount, 0);

        final bFolders = await (b.db.select(b.db.archiveFolders)).get();
        expect(bFolders.map((f) => f.id), containsAll([folder.id, sub.id]));
        expect(bFolders.firstWhere((f) => f.id == sub.id).parentId, folder.id);
        final bSmart = await b.db.select(b.db.smartFolders).get();
        expect(bSmart.map((s) => s.id), contains(smart.id));
        final bRules = await b.db.select(b.db.routingRules).get();
        expect(bRules.map((r) => r.id), contains(rule.id));
        expect(bRules.firstWhere((r) => r.id == rule.id).priority, 5);
        final bTerms = await b.db.select(b.db.folderClassifierTerms).get();
        expect(
          bTerms.where((x) => x.folderId == sub.id).map((x) => x.term),
          containsAll(['ространснадзор', '16 фз']),
        );
        final bBatches = await b.db.select(b.db.routingBatches).get();
        expect(bBatches.map((x) => x.id), contains(batchId));

        // Delete rule tombstone syncs as well.
        await routingA.deleteRule(rule.id);
        final logs2 = await a.db.select(a.db.syncChangelogs).get();
        final entry = ChangelogEntry(
          hlcTs: logs2.last.hlcTs,
          entityType: logs2.last.entityType,
          entityId: logs2.last.entityId,
          operation: logs2.last.operation,
          payload: (jsonDecode(logs2.last.payloadJson) as Map)
              .cast<String, dynamic>(),
          originDeviceId: logs2.last.originDeviceId,
        );
        await b.db.transaction(
          () => engine.applyEntries(b.db, [
            entry,
          ], localDeviceId: b.repo.deviceId),
        );
        final deleted = await (b.db.select(
          b.db.routingRules,
        )..where((r) => r.id.equals(rule.id))).getSingle();
        expect(deleted.isDeleted, 1);
      },
    );
  });

  group('A2 FTS5 snippets & thumbnails', () {
    test(
      'FTS5 snippet highlights OCR text, inventory code and physical location',
      () async {
        final t = await openTestRepo(name: 'archive_fts');
        addTearDown(t.dispose);
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Предписание по пожарной безопасности'),
        );
        final attRes = await t.repo.addAttachmentBytes(
          doc.id,
          Uint8List.fromList(utf8.encode('fake pdf scan bytes')),
          filename: 'scan.pdf',
          mimeType: 'application/pdf',
        );
        final att = attRes.attachment!;
        await t.repo.updateAttachmentOcr(
          att.id,
          ocrText: 'Настоящее предписание выдано органами государственного пожарного надзора.',
          qualityScore: 91,
          status: 'done',
        );
        await t.repo.patchDocument(
          doc.id,
          const DocumentsCompanion(
            inventoryCode: d.Value('DOC-0042'),
            physicalLocation: d.Value('Сейф, верхняя полка 2'),
          ),
        );

        final ocrHits = await t.db.ftsSearchSnippets('пожарного');
        expect(ocrHits, isNotEmpty);
        expect(ocrHits.first.documentId, doc.id);
        expect(ocrHits.first.snippet, contains('[[пожарного]]'));

        final invHits = await t.db.ftsSearchSnippets('DOC-0042');
        expect(invHits.map((h) => h.documentId), contains(doc.id));
        expect(
          invHits.first.snippet.replaceAll(']]', '').replaceAll('[[', ''),
          contains('DOC-0042'),
        );
        expect(invHits.first.snippet, contains('[['));

        final locHits = await t.db.ftsSearchSnippets('верхняя');
        expect(locHits.map((h) => h.documentId), contains(doc.id));
        expect(locHits.any((h) => h.snippet.contains('[[верхняя]]')), isTrue);
      },
    );

    test('ThumbnailGenerator produces encrypted WebP <= 30 KB', () async {
      final t = await openTestRepo(name: 'archive_thumb');
      addTearDown(t.dispose);
      final im = img.Image(width: 900, height: 700, numChannels: 3);
      for (var y = 0; y < im.height; y++) {
        for (var x = 0; x < im.width; x++) {
          im.setPixelRgb(
            x,
            y,
            (x * 255 ~/ im.width),
            (y * 255 ~/ im.height),
            ((x ^ y) & 0xff),
          );
        }
      }
      final png = Uint8List.fromList(img.encodePng(im));
      final webp = await ThumbnailGenerator.generateWebP(
        png,
        mimeType: 'image/png',
        filename: 'photo.png',
      );
      expect(webp, isNotNull);
      expect(ThumbnailGenerator.isWebP(webp!), isTrue);
      expect(webp.length, lessThanOrEqualTo(ThumbnailGenerator.maxThumbBytes));
      final stored = await t.blobs.encryptBytes(webp, t.dek);
      final decrypted = await t.blobs.decryptBytes(stored.blobUuid, t.dek);
      expect(decrypted, webp);
      // Thin fallback for tiny images is also handled purely.
      final tiny = ThumbnailGenerator.transcodeToWebP(
        Uint8List.fromList(img.encodeJpg(img.Image(width: 32, height: 32))),
      );
      expect(tiny, isNotNull);
      expect(ThumbnailGenerator.isWebP(tiny!), isTrue);
    });
  });

  group('A3 Bulk import, dedup and smart folders', () {
    test(
      'imports recursively, preserves folder tree and catches duplicates',
      () async {
        final t = await openTestRepo(name: 'archive_bulk');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final src = Directory(p.join(t.dir.path, 'import_src'));
        Directory(p.join(src.path, 'Contracts', '2026'))
            .createSync(recursive: true);
        Directory(p.join(src.path, 'Invoices')).createSync(recursive: true);
        final names = <String>[];
        for (var i = 0; i < 45; i++) {
          final sub = i % 3 == 0
              ? p.join('Contracts', '2026')
              : (i % 3 == 1 ? 'Invoices' : '');
          final name = 'doc_${i.toString().padLeft(2, '0')}.txt';
          final f = File(p.join(src.path, sub, name));
          f.parent.createSync(recursive: true);
          f.writeAsStringSync('Document unique payload #$i ' * 8);
          names.add(f.path);
        }
        for (var i = 0; i < 5; i++) {
          File(p.join(src.path, 'copy_$i.txt'))
              .writeAsBytesSync(File(names[i]).readAsBytesSync());
        }
        final service = BulkImportService(repo: t.repo, archive: arch);
        final preview = service.scanDirectory(src);
        expect(preview.fileCount, 50);
        expect(
          preview.folders,
          containsAll(['Contracts', 'Contracts/2026', 'Invoices']),
        );
        final asyncPreview = await service.scanDirectoryAsync(src);
        expect(asyncPreview.fileCount, 50);
        expect(asyncPreview.folders, preview.folders);

        final importedIds = <String>[];
        var progressCalls = 0;
        final state = await service.importDirectory(
          src,
          options: BulkImportOptions(
            preserveStructure: true,
            queueOcr: false,
            toArchive: true,
            workspaceId: await t.repo.defaultWorkspaceId(),
          ),
          onProgress: (_) => progressCalls++,
          onFileImported: (docId, attId) async => importedIds.add(docId),
        );
        expect(state.status, BulkImportStatus.done);
        expect(state.totalFiles, 50);
        expect(state.processedFiles, 50);
        expect(state.importedFiles, 45);
        expect(state.duplicateFiles, 5);
        expect(state.failedFiles, 0);
        expect(importedIds.length, 45);
        expect(progressCalls, greaterThan(10));

        final folders = await arch.allFolders();
        final namesSet = folders.map((f) => f.name).toSet();
        expect(namesSet, containsAll(['Contracts', '2026', 'Invoices']));
        expect(state.createdFolders, 3);
        // Verify one imported contract lives under Contracts/2026 and is archived.
        final view = await t.repo.loadView(importedIds.first);
        expect(view!.isArchived, isTrue);
        expect(
          _folderPath(folders, view.doc.folderId),
          contains('Contracts / 2026'),
        );
        // No second import of duplicates: running again adds nothing.
        final again = await service.importDirectory(
          src,
          options: BulkImportOptions(queueOcr: false),
        );
        expect(again.importedFiles, 0);
        expect(again.duplicateFiles, 50);
        expect(
          (await t.repo.loadAllViews())
              .where((v) => v.doc.isDeleted == 0)
              .length,
          45,
        );

        // Cancellation token works before the first file.
        final cancelSrc = Directory(p.join(t.dir.path, 'cancel_src'))
          ..createSync(recursive: true);
        File(p.join(cancelSrc.path, 'one.txt')).writeAsStringSync('cancel me');
        final control = BulkImportControl()..cancel();
        final cancelled = await service.importDirectory(
          cancelSrc,
          options: const BulkImportOptions(queueOcr: false),
          control: control,
        );
        expect(cancelled.status, BulkImportStatus.cancelled);
        expect(cancelled.importedFiles, 0);
      },
    );

    test(
      'DeduplicationService finds duplicate SHA groups and empty cards',
      () async {
        final t = await openTestRepo(name: 'archive_dedup');
        addTearDown(t.dispose);
        final first = await t.repo.createDocument(
          const DocumentDraft(title: 'Первый договор'),
        );
        final second = await t.repo.createDocument(
          const DocumentDraft(title: 'Второй договор'),
        );
        await t.repo.createDocument(
          const DocumentDraft(title: 'Пустая карточка'),
        );
        final res = await t.repo.addAttachmentBytes(
          first.id,
          Uint8List.fromList(utf8.encode('same binary payload')),
          filename: 'contract.pdf',
          mimeType: 'application/pdf',
        );
        final att = res.attachment!;
        await t.repo.addExistingAttachmentToDocument(second.id, att.id);

        final audit = const DeduplicationService().audit(
          views: await t.repo.loadAllViews(),
        );
        expect(audit.groups.length, 1);
        expect(audit.groups.first.files.length, 2);
        expect(audit.groups.first.description, contains('Первый договор'));
        expect(
          audit.emptyCards.map((e) => e.title),
          contains('Пустая карточка'),
        );
        expect(audit.duplicateFileCount, 1);
        expect(audit.isClean, isFalse);
      },
    );

    test('SmartFolderQuery matches retention, paperless, pins and unconfirmed routes', () async {
      final t = await openTestRepo(name: 'archive_smart');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        DocumentDraft(
          title: 'Умный документ',
          retentionUntil: DateTime(2020, 1, 1),
          customFields: {'k': 'v'},
        ),
      );
      final view = await t.repo.loadView(doc.id);
      expect(view!.isRetentionDue, isTrue);
      expect(
        const SmartFolderQuery(retentionDueOnly: true).matches(view),
        isTrue,
      );
      expect(
        const SmartFolderQuery(pinnedOfflineOnly: true).matches(view),
        isFalse,
      );
      expect(
        const SmartFolderQuery(onlyWithoutPaper: true).matches(view),
        isFalse,
      );
      await t.repo.patchDocument(
        doc.id,
        const DocumentsCompanion(
          isPinnedOffline: d.Value(1),
          physicalStatus: d.Value('digital_only'),
        ),
      );
      final pinnedView = await t.repo.loadView(doc.id);
      expect(
        const SmartFolderQuery(pinnedOfflineOnly: true).matches(pinnedView!),
        isTrue,
      );
      expect(
        const SmartFolderQuery(onlyWithoutPaper: true).matches(pinnedView),
        isTrue,
      );
      await t.repo.patchDocument(
        doc.id,
        const DocumentsCompanion(
          physicalStatus: d.Value('on_hand'),
          physicalLocation: d.Value('Сейф'),
        ),
      );
      final paperView = await t.repo.loadView(doc.id);
      expect(
        const SmartFolderQuery(onlyWithoutPaper: true).matches(paperView!),
        isFalse,
      );
      expect(
        const SmartFolderQuery(hasOriginal: true).matches(paperView),
        isTrue,
      );

      final arch = ArchiveRepository(repo: t.repo);
      final smart = await arch.saveSmartFolder(
        name: 'К утилизации',
        query: const SmartFolderQuery(retentionDueOnly: true),
      );
      final matched = await arch.smartFolderViews(smart);
      expect(matched.map((v) => v.id), contains(doc.id));
    });
  });

  group('A4 AutoRouter engine and presets', () {
    test('bundled presets classify 20 texts with >= 90% accuracy', () async {
      final t = await openTestRepo(name: 'archive_router');
      addTearDown(t.dispose);
      final arch = ArchiveRepository(repo: t.repo);
      await _importAllPresets(t, arch);
      final routing = await _routing(t, arch);
      final engine = AutoRouterEngine(archive: arch, routing: routing);

      final samples =
          <({String expected, String issuer, String owner, String ocr})>[
            (
              expected: 'Пожарная безопасность',
              issuer: 'ГУ МЧС России по г. Москве',
              owner: '',
              ocr: 'Предписание об устранении нарушений пожарной безопасности',
            ),
            (
              expected: 'Пожарная безопасность',
              issuer: 'Отдел ГПН',
              owner: '',
              ocr: 'Государственный пожарный надзор провёл проверку',
            ),
            (
              expected: 'Пожарная безопасность',
              issuer: '',
              owner: '',
              ocr: 'Регламент технического обслуживания АПС и СОУЭ',
            ),
            (
              expected: 'Пожарная безопасность',
              issuer: '',
              owner: '',
              ocr: 'Протокол проверки знаний по пожарно-техническому минимуму ПТМ',
            ),
            (
              expected: 'Транспортная безопасность',
              issuer: 'Ространснадзор',
              owner: '',
              ocr: 'Акт проверки исполнения требований 16-ФЗ',
            ),
            (
              expected: 'Транспортная безопасность',
              issuer: '',
              owner: 'ООО Логистика',
              ocr: 'Оценка уязвимости и план обеспечения транспортной безопасности ПОТБ',
            ),
            (
              expected: 'Транспортная безопасность',
              issuer: '',
              owner: '',
              ocr: 'Свидетельство об аттестации сил ОТБ',
            ),
            (
              expected: 'Транспортная безопасность',
              issuer: 'УГАН',
              owner: '',
              ocr: 'Предписание по постановлению 1640',
            ),
            (
              expected: 'ГО и ЧС',
              issuer: '',
              owner: '',
              ocr: 'Протокол КЧС и комиссия по предупреждению чрезвычайных ситуаций',
            ),
            (
              expected: 'ГО и ЧС',
              issuer: '',
              owner: '',
              ocr: 'Убежище ЗСГО, средства индивидуальной защиты СИЗ и противогаз',
            ),
            (
              expected: 'ГО и ЧС',
              issuer: '',
              owner: '',
              ocr: 'План действий при угрозе ЧС, учения и тренировка формирований',
            ),
            (
              expected: 'ГО и ЧС',
              issuer: '',
              owner: '',
              ocr: 'НФГО и аттестация формирований',
            ),
            (
              expected: 'Договоры и контрагенты',
              issuer: 'ООО Ромашка',
              owner: '',
              ocr: 'Договор поставки и спецификация, акт выполненных работ',
            ),
            (
              expected: 'Договоры и контрагенты',
              issuer: 'ООО Василёк',
              owner: '',
              ocr: 'Дополнительное соглашение к договору, УПД и счёт-фактура',
            ),
            (
              expected: 'Договоры и контрагенты',
              issuer: 'ИП Петров',
              owner: '',
              ocr: 'Договор аренды помещения',
            ),
            (
              expected: 'Договоры и контрагенты',
              issuer: 'АО Контрагент',
              owner: '',
              ocr: 'Акт выполненных работ по договору подряда',
            ),
            (
              expected: 'Личное / Авто',
              issuer: '',
              owner: 'Иванов И.И.',
              ocr: 'Полис ОСАГО и КАСКО, СТС и диагностическая карта',
            ),
            (
              expected: 'Личное / Недвижимость и ЖКХ',
              issuer: '',
              owner: '',
              ocr: 'Выписка из ЕГРН и квитанция ЖКХ за квартиру',
            ),
            (
              expected: 'Личное / Медицина и гарантии',
              issuer: '',
              owner: '',
              ocr: 'Гарантийный талон и медицинская справка, полис ОМС',
            ),
            (
              expected: 'Личное / Авто',
              issuer: '',
              owner: 'Петров А.А.',
              ocr: 'Договор ОСАГО, заказ-наряд на ремонт автомобиля',
            ),
          ];
      var correct = 0;
      for (var i = 0; i < samples.length; i++) {
        final s = samples[i];
        final doc = await t.repo.createDocument(
          DocumentDraft(
            title: 'Документ $i',
            issuer: s.issuer,
            ownerName: s.owner,
          ),
        );
        final decision = await engine.classifyDocument(doc.id, ocrText: s.ocr);
        final path = decision?.resolvedPath ?? '';
        if (path.startsWith(s.expected)) correct++;
      }
      expect(samples.length, 20);
      expect(correct / samples.length, greaterThanOrEqualTo(0.9));
    });

    test(
      'dynamic path templates create folders and apply complex actions',
      () async {
        final t = await openTestRepo(name: 'archive_route_template');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = await _routing(t, arch);
        final rule = await routing.saveRule(
          name: 'Пожарные предписания',
          priority: 10,
          conditions: {
            'op': 'OR',
            'rules': [
              {'field': 'issuer', 'operator': 'contains', 'value': 'МЧС'},
            ],
          },
          targetPathTemplate:
              'Пожарная безопасность / Предписания МЧС / {year}',
          actions: {
            'doc_type': 'prescription',
            'tags': ['МЧС', 'Проверка'],
            'buffer_days': [30, 14, 7, 2],
            'retention_years': 5,
            'is_archived': true,
          },
        );
        expect(rule.id, isNotEmpty);
        final doc = await t.repo.createDocument(
          DocumentDraft(
            title: 'Предписание № 12',
            issuer: 'ГУ МЧС России',
            issueDate: DateTime(2026, 11, 5),
            dueDate: DateTime(2026, 12, 5),
          ),
        );
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        final decision = await engine.classifyDocument(doc.id);
        expect(decision, isNotNull);
        expect(decision!.source, 'rule');
        expect(decision.confidence, 1.0);
        expect(
          decision.resolvedPath,
          'Пожарная безопасность / Предписания МЧС / 2026',
        );
        final batchId = await engine.applyBatchSort([decision], learn: false);
        expect(batchId, isNotNull);
        final view = await t.repo.loadView(doc.id);
        expect(view!.doc.folderId, isNotNull);
        expect(
          _folderPath(await arch.allFolders(), view.doc.folderId),
          'Пожарная безопасность / Предписания МЧС / 2026',
        );
        expect(view.doc.docType, 'prescription');
        expect(view.tags.map((t) => t.name), containsAll(['МЧС', 'Проверка']));
        expect(view.doc.bufferDaysJson, contains('30'));
        expect(view.doc.retentionUntil, isNotNull);
        expect(view.isArchived, isTrue);
        expect(view.doc.routingConfirmed, 1);
        expect(view.doc.routingConfidence, 1.0);
        expect(view.doc.autoRoutedRuleId, rule.id);
        final batch = await (t.db.select(
          t.db.routingBatches,
        )..where((b) => b.id.equals(batchId!))).getSingle();
        expect(batch.isReverted, 0);

        // Batch undo restores previous folder and archive status.
        await engine.undoBatchSort(batchId!);
        final reverted = await t.repo.loadView(doc.id);
        expect(reverted!.doc.folderId, isNull);
        expect(reverted.doc.isArchived, 0);
        expect(reverted.doc.routingConfirmed, 1);
        expect(
          (await (t.db.select(
            t.db.routingBatches,
          )..where((b) => b.id.equals(batchId))).getSingle()).isReverted,
          1,
        );
      },
    );

    test(
      'thresholds: high auto-moves (0.8+), medium suggests without moving',
      () async {
        final t = await openTestRepo(name: 'archive_route_threshold');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = await _routing(t, arch);
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        final folder = await arch.createFolder(name: 'Пожарная безопасность');
        await routing.saveRule(
          name: 'МЧС high',
          priority: 10,
          conditions: {
            'op': 'OR',
            'rules': [
              {'field': 'issuer', 'operator': 'contains', 'value': 'МЧС'},
            ],
          },
          targetFolderId: folder.id,
        );
        final highDoc = await t.repo.createDocument(
          const DocumentDraft(title: 'Предписание', issuer: 'ГУ МЧС'),
        );
        final high = await engine.autoRouteDocument(highDoc.id);
        expect(high, isNotNull);
        expect(high!.confidence, greaterThanOrEqualTo(0.8));
        final highView = await t.repo.loadView(highDoc.id);
        expect(highView!.doc.folderId, folder.id);
        expect(highView.doc.routingConfirmed, 0);

        // Medium confidence: single taxonomy keyword with weight 2.0 => ~62.5%.
        final medFolder = await arch.createFolder(name: 'Договоры');
        await routing.setFolderTerms(medFolder.id, {'контрагент': 2.0});
        final medDoc = await t.repo.createDocument(
          const DocumentDraft(
            title: 'Письмо контрагента',
            issuer: 'ООО Контрагент',
          ),
        );
        final medDecision = await engine.classifyDocument(medDoc.id);
        expect(medDecision, isNotNull);
        expect(medDecision!.confidence, inInclusiveRange(0.5, 0.799));
        final med = await engine.autoRouteDocument(medDoc.id);
        expect(med, isNotNull);
        final medView = await t.repo.loadView(medDoc.id);
        expect(
          medView!.doc.folderId,
          isNull,
          reason: 'medium must not auto-move',
        );
        expect(medView.doc.routingConfirmed, 0);
        final custom = jsonDecode(medView.doc.customFieldsJson) as Map;
        expect(custom['routing_suggestion_path'], contains('Договоры'));
        expect(custom['routing_suggestion_folder_id'], medFolder.id);
        await engine.recordUserFeedback(
          documentId: medDoc.id,
          chosenFolderId: medFolder.id,
        );
        final accepted = await t.repo.loadView(medDoc.id);
        expect(accepted!.doc.folderId, medFolder.id);
        expect(accepted.doc.routingConfirmed, 1);
        expect(
          jsonDecode(accepted.doc.customFieldsJson) as Map,
          isNot(contains('routing_suggestion_path')),
        );
      },
    );

    test('manual feedback grows confidence after 3 transfers and learning uses terms', () async {
      final t = await openTestRepo(name: 'archive_route_learn');
      addTearDown(t.dispose);
      final arch = ArchiveRepository(repo: t.repo);
      final routing = await _routing(t, arch);
      final engine = AutoRouterEngine(archive: arch, routing: routing);
      final auto = await arch.createFolder(name: 'Авто');
      final med = await arch.createFolder(name: 'Медицина');

      Future<DocumentView> makeDoc(int i) => t.repo.createDocument(
        DocumentDraft(
          title: 'Полис ОСАГО КАСКО $i',
          issuer: 'Страховая компания',
          ownerName: 'Иванов Иван',
        ),
      );
      final d1 = await makeDoc(1);
      await engine.recordUserFeedback(
        documentId: d1.id,
        chosenFolderId: auto.id,
      );
      final probe1 = await makeDoc(10);
      final conf1 = (await engine.classifyDocument(probe1.id))?.confidence ?? 0;
      expect((await t.repo.loadView(d1.id))!.doc.folderId, auto.id);

      final d2 = await makeDoc(2);
      await engine.recordUserFeedback(
        documentId: d2.id,
        chosenFolderId: auto.id,
      );
      final d3 = await makeDoc(3);
      await engine.recordUserFeedback(
        documentId: d3.id,
        chosenFolderId: auto.id,
      );
      final probe2 = await makeDoc(11);
      final confAfter =
          (await engine.classifyDocument(probe2.id))?.confidence ?? 0;
      expect(confAfter, greaterThan(conf1));
      expect(confAfter, greaterThanOrEqualTo(0.5));

      // Correcting a wrong manual move decrements the old folder and increments the new.
      final d4 = await makeDoc(4);
      await engine.recordUserFeedback(
        documentId: d4.id,
        chosenFolderId: med.id,
      );
      final medBefore = (await routing.terms(folderIds: [med.id]))
          .fold<int>(0, (s, x) => s + x.learnedCount);
      expect(medBefore, greaterThan(0));
      await engine.recordUserFeedback(
        documentId: d4.id,
        chosenFolderId: auto.id,
        rejectedFolderId: med.id,
      );
      final medAfter = (await routing.terms(folderIds: [med.id]))
          .fold<int>(0, (s, x) => s + x.learnedCount);
      expect(medAfter, lessThan(medBefore));
      expect((await t.repo.loadView(d4.id))!.doc.folderId, auto.id);
    });

    test('rule min_confidence below global threshold suggests instead of auto-moving', () async {
      final t = await openTestRepo(name: 'archive_rule_threshold');
      addTearDown(t.dispose);
      final arch = ArchiveRepository(repo: t.repo);
      final routing = await _routing(t, arch);
      final engine = AutoRouterEngine(archive: arch, routing: routing);
      final folder = await arch.createFolder(name: 'Ручная проверка');
      await routing.saveRule(
        name: 'Осторожное правило',
        priority: 10,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': 'issuer', 'operator': 'contains', 'value': 'ФСБ'},
          ],
        },
        targetFolderId: folder.id,
        minConfidence: 0.6,
      );
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Письмо', issuer: 'УФСБ России'),
      );
      final decided = await engine.classifyDocument(doc.id);
      expect(decided, isNotNull);
      expect(decided!.source, 'rule');
      expect(decided.confidence, 0.6);
      await engine.autoRouteDocument(doc.id);
      final view = await t.repo.loadView(doc.id);
      expect(view!.doc.folderId, isNull);
      expect(view.doc.routingConfirmed, 0);
      expect(
        (jsonDecode(view.doc.customFieldsJson)
            as Map)['routing_suggestion_folder_id'],
        folder.id,
      );
    });

    test('rule suggestion survives raised global medium threshold', () async {
      final t = await openTestRepo(name: 'archive_rule_medium');
      addTearDown(t.dispose);
      final arch = ArchiveRepository(repo: t.repo);
      final routing = await _routing(t, arch);
      final engine = AutoRouterEngine(
        archive: arch,
        routing: routing,
        mediumThreshold: 0.65,
      );
      final folder = await arch.createFolder(name: 'Осторожно');
      await routing.saveRule(
        name: 'Низкий порог',
        priority: 10,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': 'issuer', 'operator': 'contains', 'value': 'ФСБ'},
          ],
        },
        targetFolderId: folder.id,
        minConfidence: 0.5,
      );
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Письмо 2', issuer: 'УФСБ России'),
      );
      final decided = await engine.classifyDocument(doc.id);
      expect(decided!.confidence, 0.5);
      await engine.autoRouteDocument(doc.id);
      final view = await t.repo.loadView(doc.id);
      expect(view!.doc.folderId, isNull);
      expect(
        (jsonDecode(view.doc.customFieldsJson)
            as Map)['routing_suggestion_folder_id'],
        folder.id,
      );
    });

    test('tokenizer stems Russian/English text and filters stop words', () {
      final tokens = TextTokenizer.tokenize(
        'Договоры и поставки для ООО «Ромашка» the and',
      );
      expect(tokens, contains('договор'));
      expect(tokens, isNot(contains('и')));
      expect(tokens, isNot(contains('the')));
      final counts = TextTokenizer.documentTermCounts(
        title: 'Пожарная безопасность',
        ocrText: 'пожарная сигнализация',
      );
      expect(counts.containsKey('пожарн'), isTrue);
      expect(counts.keys.any((k) => k.contains(' ')), isTrue);
      final score = const LocalClassifier().best(
        docTermCounts: counts,
        terms: const [
          ClassifierTerm(folderId: 'f1', term: 'пожарн', manualWeight: 4.0),
          ClassifierTerm(folderId: 'f2', term: 'медицин', manualWeight: 4.0),
        ],
      );
      expect(score?.folderId, 'f1');
      expect(score?.source, 'taxonomy');
    });
  });
}
