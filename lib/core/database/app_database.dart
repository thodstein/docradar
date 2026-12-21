import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'tables.dart';
export 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [
  Workspaces,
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
])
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
  int get schemaVersion => 2;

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
            await m.createAll();
            await _createFts();
          }
          if (from < 2) {
            // v2: performance indexes from section 10 of the specification.
            await _createIndexes();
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

  Future<void> removeFromFts(String documentId) async {
    await customStatement('DELETE FROM search_fts WHERE document_id = ?', [documentId]);
  }

  /// Rebuilds all FTS rows for one document from current DB state.
  Future<void> reindexDocument(String documentId) async {
    await removeFromFts(documentId);
    final doc = await (select(documents)..where((t) => t.id.equals(documentId))).getSingleOrNull();
    if (doc == null || doc.isDeleted == 1) return;

    final tagRows = await customSelect(
      'SELECT t.name AS name FROM document_tags dt JOIN tags t ON t.id = dt.tag_id '
      'WHERE dt.document_id = ? AND dt.is_deleted = 0 AND t.is_deleted = 0',
      variables: [Variable.withString(documentId)],
    ).get();
    final tagsText = tagRows.map((r) => r.read<String>('name')).join(' ');

    final atts = await (select(attachments)
          ..where((t) => t.documentId.equals(documentId) & t.isDeleted.equals(0))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .get();

    Future<void> insertRow(String? attachmentId, String ocr) => customStatement(
          'INSERT INTO search_fts(document_id, attachment_id, title, doc_number, issuer, '
          'owner_name, physical_location, tags_text, notes_text, ocr_text) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            doc.id,
            attachmentId,
            doc.title,
            doc.docNumber ?? '',
            doc.issuer ?? '',
            doc.ownerName ?? '',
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
    final docs = await (select(documents)..where((t) => t.isDeleted.equals(0))).get();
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
