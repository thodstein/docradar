import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'tables.dart';
export 'tables.dart';

part 'app_database.g.dart';

/// Result row for FTS5 snippet/highlight search.
class FtsSnippetHit {
  const FtsSnippetHit({
    required this.documentId,
    this.attachmentId,
    required this.snippet,
    required this.rank,
  });

  final String documentId;
  final String? attachmentId;
  final String snippet;
  final double rank;
}

@DriftDatabase(
  tables: [
    Workspaces,
    ArchiveFolders,
    Documents,
    ActionItems,
    Attachments,
    Tags,
    DocumentTags,
    DocumentLinks,
    Dossiers,
    DossierRequirements,
    AuditEntries,
    SavedPresets,
    PairedDevices,
    SyncChangelogs,
    SyncBlobQueues,
    SyncConflicts,
    SmartFolders,
    RoutingRules,
    FolderClassifierTerms,
    RoutingBatches,
    WebSessions,
    PowerSchedules,
    PowerEventsLogs,
    TgBridgeQueues,
    AiProviders,
    AiPrivacyRules,
    AiDocumentInsights,
    AiRagSessions,
    AiRagMessages,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Unencrypted in-memory database for unit tests and widget tests.
  factory AppDatabase.memory() => AppDatabase(NativeDatabase.memory());

  /// Opens a SQLCipher-encrypted database. [dbKey] is HKDF-SHA256(DEK,
  /// "sqlcipher"), i.e. 32 bytes. The SQLite3 native-assets hook in pubspec
  /// selects the SQLCipher build (`pragma cipher_version` confirms it).
  static AppDatabase openEncrypted(File file, Uint8List dbKey) {
    file.parent.createSync(recursive: true);
    final hex = dbKey.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final executor = NativeDatabase.createInBackground(
      file,
      setup: (db) {
        db.execute("PRAGMA key = \"x'$hex'\"");
        db.execute('PRAGMA cipher_memory_security = ON');
        db.execute('PRAGMA foreign_keys = ON');
        db.execute('PRAGMA journal_mode = WAL');
        db.execute('PRAGMA synchronous = NORMAL');
      },
    );
    return AppDatabase(executor);
  }

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createFts();
      await _createIndexes();
    },
    onUpgrade: (m, from, to) async {
      // Versioned, data-preserving migrations. Never drop user tables.
      if (from < 1) {
        // Pre-versioned vaults: create the full current schema and stop.
        // (Archive tables already exist, so the v3 additive steps must not
        // run again; indexes are created once all tables are present.)
        await m.createAll();
        await _createFts();
        await _createIndexes();
        return;
      }
      if (from < 3) {
        // v3: Archive module. Additive tables/columns only; FTS5 is a derived
        // index so it is rebuilt to include inventory_code.
        await m.createTable(archiveFolders);
        await m.createTable(smartFolders);
        await m.createTable(routingRules);
        await m.createTable(folderClassifierTerms);
        await m.createTable(routingBatches);
        for (final column in [
          documents.folderId,
          documents.isArchived,
          documents.archivedAt,
          documents.physicalStatus,
          documents.inventoryCode,
          documents.retentionUntil,
          documents.isLocked,
          documents.isPinnedOffline,
          documents.autoRoutedRuleId,
          documents.routingConfidence,
          documents.routingConfirmed,
        ]) {
          await m.addColumn(documents, column);
        }
        for (final column in [
          attachments.thumbNonceB64,
          attachments.isCachedLocally,
          attachments.syncedToPrimary,
          attachments.lastAccessedAt,
        ]) {
          await m.addColumn(attachments, column);
        }
        for (final column in [
          pairedDevices.deviceRole,
          pairedDevices.vpnHost,
          pairedDevices.vpnPort,
          pairedDevices.fallbackMirrorEnabled,
        ]) {
          await m.addColumn(pairedDevices, column);
        }
        await customStatement('DROP TABLE IF EXISTS search_fts');
        await _createFts();
        await customStatement(
          "UPDATE documents SET is_archived = 1, archived_at = COALESCE(archived_at, updated_at) WHERE status_override = 'archived'",
        );
        await rebuildFts();
        // Indexes are created in beforeOpen after the v5 additive columns
        // exist; creating them here would fail on true v1/v2 databases.
      }
      if (from < 4) {
        // v4: existing paired primary vaults keep the previously working
        // fallback-mirror behaviour after the explicit opt-out flag appeared.
        await customStatement(
          "UPDATE paired_devices SET fallback_mirror_enabled = 1 "
          "WHERE device_role = 'primary_vault'",
        );
      }
      Future<bool> hasTable(String name) async {
        final rows = await customSelect(
          "SELECT name FROM sqlite_master WHERE type='table' AND name = ?",
          variables: [Variable.withString(name)],
        ).get();
        return rows.isNotEmpty;
      }

      Future<bool> hasColumn(String table, String column) async {
        final rows = await customSelect('PRAGMA table_info($table)').get();
        return rows.any((r) => r.data['name'] == column);
      }

      if (from < 5) {
        // v5: Enhancements E2/E4/E5 + Web access. Strictly additive: paired
        // signature attachments, WoL MAC, financial calendar fields and the
        // web session journal. Existence checks keep the migration idempotent
        // for partially upgraded/legacy test databases.
        if (!await hasTable('web_sessions')) {
          await m.createTable(webSessions);
        }
        if (!await hasColumn('attachments', 'parent_attachment_id')) {
          await m.addColumn(attachments, attachments.parentAttachmentId);
        }
        if (!await hasColumn('paired_devices', 'mac_address')) {
          await m.addColumn(pairedDevices, pairedDevices.macAddress);
        }
        if (!await hasColumn('documents', 'cost_amount')) {
          await m.addColumn(documents, documents.costAmount);
        }
        if (!await hasColumn('documents', 'cost_currency')) {
          await m.addColumn(documents, documents.costCurrency);
        }
        await customStatement(
          'UPDATE documents SET cost_amount = estimated_cost '
          'WHERE cost_amount IS NULL AND estimated_cost IS NOT NULL',
        );
        await customStatement(
          "UPDATE documents SET cost_currency = currency "
          "WHERE cost_currency = 'RUB' AND currency IS NOT NULL AND currency != ''",
        );
      }
      if (from < 6) {
        // v6: TZ v2.0 expansion — Power scheduling, Telegram E2EE bridge queue,
        // Hybrid AI orchestrator & Privacy Gate, Smart Inspector insights,
        // persistent RAG sessions, and physical Archive Serial Number (ASN).
        if (!await hasColumn('documents', 'asn_number')) {
          await m.addColumn(documents, documents.asnNumber);
        }
        if (!await hasTable('power_schedules')) {
          await m.createTable(powerSchedules);
        }
        if (!await hasTable('power_events_log')) {
          await m.createTable(powerEventsLogs);
        }
        if (!await hasTable('tg_bridge_queue')) {
          await m.createTable(tgBridgeQueues);
        }
        if (!await hasTable('ai_providers')) {
          await m.createTable(aiProviders);
        }
        if (!await hasTable('ai_privacy_rules')) {
          await m.createTable(aiPrivacyRules);
        }
        if (!await hasTable('ai_document_insights')) {
          await m.createTable(aiDocumentInsights);
        }
        if (!await hasTable('ai_rag_sessions')) {
          await m.createTable(aiRagSessions);
        }
        if (!await hasTable('ai_rag_messages')) {
          await m.createTable(aiRagMessages);
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await _createFts();
      await _createIndexes();
    },
  );

  Future<void> _createIndexes() async {
    const statements = [
      'CREATE INDEX IF NOT EXISTS idx_docs_workspace_due ON documents(workspace_id, is_deleted, due_date)',
      'CREATE INDEX IF NOT EXISTS idx_docs_inbox ON documents(is_inbox, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_docs_number_issue ON documents(doc_number, issue_date, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_docs_custody ON documents(custody_status, custody_return_due, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_items_doc ON action_items(document_id, is_deleted, due_date)',
      'CREATE INDEX IF NOT EXISTS idx_att_doc ON attachments(document_id, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_att_ocr ON attachments(ocr_status)',
      'CREATE INDEX IF NOT EXISTS idx_att_sha256 ON attachments(sha256_hash, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_dossier_req ON dossier_requirements(dossier_id, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_changelog_hlc ON sync_changelog(hlc_ts)',
      'CREATE INDEX IF NOT EXISTS idx_archive_folders_parent ON archive_folders(parent_id, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_archive_folders_workspace ON archive_folders(workspace_id, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_smart_folders_workspace ON smart_folders(workspace_id, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_routing_rules_priority ON routing_rules(workspace_id, is_enabled, priority)',
      'CREATE INDEX IF NOT EXISTS idx_classifier_term ON folder_classifier_terms(term)',
      'CREATE INDEX IF NOT EXISTS idx_docs_folder ON documents(folder_id, is_archived, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_docs_cost_due ON documents(cost_amount, due_date, is_deleted)',
      'CREATE INDEX IF NOT EXISTS idx_att_parent ON attachments(parent_attachment_id)',
      'CREATE INDEX IF NOT EXISTS idx_web_sessions_seen ON web_sessions(last_seen_at)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_docs_asn ON documents(asn_number) WHERE asn_number IS NOT NULL',
      'CREATE INDEX IF NOT EXISTS idx_power_events_ts ON power_events_log(timestamp_utc)',
      'CREATE INDEX IF NOT EXISTS idx_tg_queue_status ON tg_bridge_queue(status, created_at_utc)',
      'CREATE INDEX IF NOT EXISTS idx_ai_providers_priority ON ai_providers(is_enabled, priority_order)',
      'CREATE INDEX IF NOT EXISTS idx_ai_privacy_scope ON ai_privacy_rules(scope_type, scope_id)',
      'CREATE INDEX IF NOT EXISTS idx_ai_rag_messages_session ON ai_rag_messages(session_id, created_at_utc)',
    ];
    for (final sql in statements) {
      await customStatement(sql);
    }
  }

  Future<void> _createFts() async {
    await customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS search_fts USING fts5(
        document_id UNINDEXED,
        attachment_id UNINDEXED,
        title,
        doc_number,
        issuer,
        owner_name,
        inventory_code,
        physical_location,
        tags_text,
        notes_text,
        ocr_text,
        tokenize = 'unicode61 remove_diacritics 2'
      )
    ''');
  }

  /// Returns the SQLCipher version string (empty when built with SQLite).
  Future<String> cipherVersion() async {
    try {
      final rows = await customSelect('PRAGMA cipher_version').get();
      if (rows.isEmpty) return '';
      return rows.first.data.values.first?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  static String _ftsQuery(String raw) {
    final tokens = RegExp(r'[\p{L}\p{N}]+', unicode: true)
        .allMatches(raw.toLowerCase().replaceAll('ё', 'е'))
        .map((m) => m.group(0)!)
        .where((t) => t.isNotEmpty)
        .take(8)
        .toList();
    if (tokens.isEmpty) return '';
    return tokens.map((t) => '"$t"*').join(' AND ');
  }

  /// Full-text prefix search over titles, numbers, tags, storage locations,
  /// notes and OCR text. Typically well under 150 ms for 5 000+ documents.
  Future<List<String>> ftsSearch(String rawQuery, {int limit = 5000}) async {
    final match = _ftsQuery(rawQuery);
    if (match.isEmpty) return const [];
    try {
      final rows = await customSelect(
        'SELECT document_id, MIN(rank) AS r FROM search_fts '
        'WHERE search_fts MATCH ? GROUP BY document_id ORDER BY r LIMIT ?',
        variables: [Variable.withString(match), Variable.withInt(limit)],
      ).get();
      return rows.map((r) => r.read<String>('document_id')).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Full-text search with FTS5 `snippet()` highlights (`[[...]]` markers).
  Future<List<FtsSnippetHit>> ftsSearchSnippets(
    String rawQuery, {
    int limit = 100,
  }) async {
    final match = _ftsQuery(rawQuery);
    if (match.isEmpty) return const [];
    try {
      final rows = await customSelect(
        'SELECT document_id, attachment_id, '
        "snippet(search_fts, -1, '[[', ']]', '…', 18) AS snip, rank "
        'FROM search_fts WHERE search_fts MATCH ? '
        'ORDER BY rank LIMIT ?',
        variables: [Variable.withString(match), Variable.withInt(limit)],
      ).get();
      final seen = <String>{};
      final out = <FtsSnippetHit>[];
      for (final r in rows) {
        final id = r.read<String>('document_id');
        if (!seen.add(id)) continue;
        out.add(
          FtsSnippetHit(
            documentId: id,
            attachmentId: r.readNullable<String>('attachment_id'),
            snippet: r.read<String>('snip'),
            rank: r.read<double?>('rank') ?? 0,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> removeFromFts(String documentId) async {
    await customStatement('DELETE FROM search_fts WHERE document_id = ?', [
      documentId,
    ]);
  }

  /// Rebuilds all FTS rows for one document from current DB state.
  Future<void> reindexDocument(String documentId) async {
    await removeFromFts(documentId);
    final doc = await (select(
      documents,
    )..where((t) => t.id.equals(documentId))).getSingleOrNull();
    if (doc == null || doc.isDeleted == 1) return;

    final tagRows = await customSelect(
      'SELECT t.name AS name FROM document_tags dt JOIN tags t ON t.id = dt.tag_id '
      'WHERE dt.document_id = ? AND dt.is_deleted = 0 AND t.is_deleted = 0',
      variables: [Variable.withString(documentId)],
    ).get();
    final tagsText = tagRows.map((r) => r.read<String>('name')).join(' ');

    final atts =
        await (select(attachments)
              ..where(
                (t) => t.documentId.equals(documentId) & t.isDeleted.equals(0),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();

    Future<void> insertRow(String? attachmentId, String ocr) => customStatement(
      'INSERT INTO search_fts(document_id, attachment_id, title, doc_number, issuer, '
      'owner_name, inventory_code, physical_location, tags_text, notes_text, ocr_text) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        doc.id,
        attachmentId,
        doc.title,
        doc.docNumber ?? '',
        doc.issuer ?? '',
        doc.ownerName ?? '',
        doc.inventoryCode ?? '',
        doc.physicalLocation ?? '',
        tagsText,
        doc.notes ?? '',
        ocr,
      ],
    );

    if (atts.isEmpty) {
      await insertRow(null, '');
      return;
    }
    for (final att in atts) {
      var text = '';
      final gz = att.ocrTextGz;
      if (gz != null && gz.isNotEmpty) {
        try {
          text = utf8.decode(gzip.decode(gz), allowMalformed: true);
        } catch (_) {
          text = '';
        }
      }
      await insertRow(att.id, text);
    }
  }

  Future<void> rebuildFts() async {
    await customStatement('DELETE FROM search_fts');
    final docs = await (select(
      documents,
    )..where((t) => t.isDeleted.equals(0))).get();
    for (final doc in docs) {
      await reindexDocument(doc.id);
    }
  }

  Future<Set<String>> allAttachmentShas() async {
    final rows = await customSelect(
      'SELECT DISTINCT sha256_hash FROM attachments WHERE is_deleted = 0',
    ).get();
    return rows.map((r) => r.read<String>('sha256_hash')).toSet();
  }
}

/// Path-safe SQLCipher database file name for a vault.
String databaseFileName(String vaultId) =>
    'vault_${vaultId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.db';

String blobFilePath(String vaultDir, String blobUuid) =>
    p.join(vaultDir, 'blobs', '$blobUuid.enc');
