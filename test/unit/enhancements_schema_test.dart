import 'dart:io';

import 'package:docradar/core/database/app_database.dart';
import 'package:drift/drift.dart' as d;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'v4→v5 migration adds web sessions, signatures, MAC and cost backfill',
    () async {
      final dir = Directory.systemTemp.createTempSync('docradar_migrate_v5_');
      addTearDown(() {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final file = File(p.join(dir.path, 'legacy_v4.db'));
      var db = AppDatabase(NativeDatabase(file));
      await db.customSelect('SELECT 1').get();
      await db
          .into(db.workspaces)
          .insert(
            WorkspacesCompanion.insert(
              id: 'w1',
              name: 'Работа',
              hlcUpdatedAt: 'hlc-1',
              originDeviceId: 'dev',
              updatedAt: 1,
            ),
          );
      await db
          .into(db.documents)
          .insert(
            DocumentsCompanion.insert(
              id: 'd1',
              workspaceId: 'w1',
              docType: 'contract',
              title: 'Договор',
              estimatedCost: const d.Value(1234.5),
              currency: const d.Value('USD'),
              hlcUpdatedAt: 'hlc-2',
              originDeviceId: 'dev',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
      // Reconstruct a v4 schema by removing the additive v5 objects.
      await db.customStatement('DROP INDEX IF EXISTS idx_docs_cost_due');
      await db.customStatement('DROP INDEX IF EXISTS idx_att_parent');
      await db.customStatement('DROP INDEX IF EXISTS idx_web_sessions_seen');
      await db.customStatement('ALTER TABLE documents DROP COLUMN cost_amount');
      await db.customStatement(
        'ALTER TABLE documents DROP COLUMN cost_currency',
      );
      await db.customStatement(
        'ALTER TABLE attachments DROP COLUMN parent_attachment_id',
      );
      await db.customStatement(
        'ALTER TABLE paired_devices DROP COLUMN mac_address',
      );
      await db.customStatement('DROP TABLE web_sessions');
      await db.customStatement('PRAGMA user_version = 4');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(db.schemaVersion, 5);
      final doc = await (db.select(
        db.documents,
      )..where((t) => t.id.equals('d1'))).getSingle();
      expect(doc.estimatedCost, 1234.5);
      expect(doc.costAmount, 1234.5);
      expect(doc.currency, 'USD');
      expect(doc.costCurrency, 'USD');

      final docCols =
          (await db.customSelect('PRAGMA table_info(documents)').get())
              .map((r) => r.data['name'].toString())
              .toSet();
      expect(docCols, containsAll(['cost_amount', 'cost_currency']));
      final attCols =
          (await db.customSelect('PRAGMA table_info(attachments)').get())
              .map((r) => r.data['name'].toString())
              .toSet();
      expect(attCols, contains('parent_attachment_id'));
      final pairCols =
          (await db.customSelect('PRAGMA table_info(paired_devices)').get())
              .map((r) => r.data['name'].toString())
              .toSet();
      expect(pairCols, contains('mac_address'));
      final tables =
          (await db
                  .customSelect(
                    "SELECT name FROM sqlite_master WHERE type='table'",
                  )
                  .get())
              .map((r) => r.data['name'].toString())
              .toSet();
      expect(tables, contains('web_sessions'));
      // The new session journal is usable after migration.
      await db
          .into(db.webSessions)
          .insert(
            WebSessionsCompanion.insert(
              id: 'session-1',
              createdAt: 1,
              lastSeenAt: 1,
              clientIp: const d.Value('127.0.0.1'),
              userAgent: const d.Value('test'),
            ),
          );
      expect(await db.select(db.webSessions).get(), hasLength(1));
    },
  );

  test(
    'true v1/v2 → v5 upgrade succeeds with archive and web schema',
    () async {
      for (final legacyVersion in const [1, 2]) {
        final dir = Directory.systemTemp.createTempSync(
          'docradar_migrate_v${legacyVersion}_v5_',
        );
        addTearDown(() {
          try {
            if (dir.existsSync()) dir.deleteSync(recursive: true);
          } catch (_) {}
        });
        final file = File(p.join(dir.path, 'legacy_v$legacyVersion.db'));
        var db = AppDatabase(NativeDatabase(file));
        await db.customSelect('SELECT 1').get();
        await db
            .into(db.workspaces)
            .insert(
              WorkspacesCompanion.insert(
                id: 'w1',
                name: 'Работа',
                hlcUpdatedAt: 'hlc-1',
                originDeviceId: 'dev',
                updatedAt: 1,
              ),
            );
        await db.customStatement('PRAGMA foreign_keys = OFF');
        // Remove v5 objects first, then v3 objects (a genuine legacy schema).
        for (final idx in const [
          'idx_docs_cost_due',
          'idx_att_parent',
          'idx_web_sessions_seen',
        ]) {
          await db.customStatement('DROP INDEX IF EXISTS $idx');
        }
        for (final table in const ['web_sessions']) {
          await db.customStatement('DROP TABLE IF EXISTS $table');
        }
        for (final pair in const [
          ['documents', 'cost_amount'],
          ['documents', 'cost_currency'],
          ['attachments', 'parent_attachment_id'],
          ['paired_devices', 'mac_address'],
        ]) {
          await db.customStatement(
            'ALTER TABLE ${pair[0]} DROP COLUMN ${pair[1]}',
          );
        }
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
          await db.customStatement('ALTER TABLE attachments DROP COLUMN $col');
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
        expect(
          tables,
          containsAll([
            'web_sessions',
            'archive_folders',
            'smart_folders',
            'routing_rules',
            'folder_classifier_terms',
            'routing_batches',
            'search_fts',
          ]),
          reason: 'v$legacyVersion -> v5 missing tables',
        );
        final docCols =
            (await db.customSelect('PRAGMA table_info(documents)').get())
                .map((r) => r.data['name'].toString())
                .toSet();
        expect(
          docCols,
          containsAll([
            'folder_id',
            'is_locked',
            'cost_amount',
            'cost_currency',
          ]),
        );
        final indexes =
            (await db
                    .customSelect(
                      "SELECT name FROM sqlite_master WHERE type = 'index'",
                    )
                    .get())
                .map((r) => r.data['name'].toString())
                .toSet();
        expect(
          indexes,
          containsAll([
            'idx_docs_folder',
            'idx_docs_cost_due',
            'idx_att_parent',
            'idx_web_sessions_seen',
          ]),
        );
        final ws = await db.select(db.workspaces).getSingle();
        expect(ws.name, 'Работа');
        await db.close();
      }
    },
  );
}
