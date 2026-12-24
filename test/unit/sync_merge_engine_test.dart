import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/sync/sync_merge_engine.dart';
import 'package:docradar/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/repo_harness.dart';

const _hlc1 = '2026-03-01T10:00:00.000Z-0001-remote';
const _hlc2 = '2026-03-01T10:01:00.000Z-0001-remote';
const _hlc3 = '2026-03-01T10:02:00.000Z-0001-remote';
const _hlcOld = '2026-03-01T09:00:00.000Z-0001-remote';
const _remoteDevice = 'device-remote-0001';

String _b64Gz(String text) =>
    base64Encode(Uint8List.fromList(gzip.encode(utf8.encode(text))));

Map<String, dynamic> _attPayload(
  String id, {
  required String docId,
  String? actionItemId,
  String role = 'primary',
  String localState = 'available',
  String ocrStatus = 'pending',
  int? quality,
  String? ocrTextGzB64,
  int sortOrder = 0,
  int isDeleted = 0,
  int? deletedAt,
  required String hlc,
  String originDeviceId = _remoteDevice,
}) => {
  'id': id,
  'document_id': docId,
  'action_item_id': actionItemId,
  'role': role,
  'original_filename': 'scan.pdf',
  'mime_type': 'application/pdf',
  'size_bytes': 128,
  'page_count': 1,
  'blob_uuid': 'blob-$id',
  'thumb_blob_uuid': null,
  'nonce_b64': base64Encode(List<int>.filled(12, 7)),
  'sha256_hash': 'a' * 64,
  'local_state': localState,
  'ocr_status': ocrStatus,
  'ocr_quality_score': quality,
  'ocr_text_gz': ocrTextGzB64,
  'sort_order': sortOrder,
  'is_deleted': isDeleted,
  'deleted_at': deletedAt,
  'hlc_updated_at': hlc,
  'origin_device_id': originDeviceId,
  'created_at': 1000,
};

ChangelogEntry _entry(
  String entityType,
  String entityId,
  Map<String, dynamic> payload,
  String hlc, {
  String operation = 'upsert',
}) => ChangelogEntry(
  hlcTs: hlc,
  entityType: entityType,
  entityId: entityId,
  operation: operation,
  payload: payload,
  originDeviceId: _remoteDevice,
);

Future<ApplyResult> _apply(
  TestRepo t,
  SyncMergeEngine engine,
  List<ChangelogEntry> entries,
) => t.db.transaction(
  () => engine.applyEntries(t.db, entries, localDeviceId: 'device-local-0001'),
);

void main() {
  late TestRepo t;
  late SyncMergeEngine engine;
  late String docId;

  setUp(() async {
    t = await openTestRepo(name: 'merge', deviceId: 'device-local-0001');
    engine = SyncMergeEngine();
    final doc = await t.repo.createDocument(const DocumentDraft(title: 'Doc'));
    docId = doc.id;
  });

  tearDown(() async {
    await t.dispose();
  });

  Future<Attachment> readAttachment(String id) => (t.db.select(
    t.db.attachments,
  )..where((a) => a.id.equals(id))).getSingle();

  group('attachment merge', () {
    test('inserts a new attachment with device-local state reset', () async {
      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload(
            'att-1',
            docId: docId,
            localState: 'available',
            hlc: _hlc1,
          ),
          _hlc1,
        ),
      ]);
      expect(res.appliedCount, 1);
      expect(res.conflictCount, 0);
      final row = await readAttachment('att-1');
      expect(row.documentId, docId);
      // Remote local-only fields are ignored until the blob is actually
      // present/downloaded on this device.
      expect(row.localState, 'missing');
      expect(row.isCachedLocally, 0);
      expect(row.syncedToPrimary, 0);
      expect(row.ocrStatus, 'pending');
      expect(row.role, 'primary');
      expect(row.isDeleted, 0);
    });

    test('rejects remote attachment with traversal blob_uuid', () async {
      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-evil',
          _attPayload(
            'att-evil',
            docId: docId,
            localState: 'available',
            hlc: _hlc1,
          )..['blob_uuid'] = r'../../outside',
          _hlc1,
        ),
      ]);
      expect(res.appliedCount, 0);
      final rows = await (t.db.select(
        t.db.attachments,
      )..where((a) => a.id.equals('att-evil'))).get();
      expect(rows, isEmpty);
    });

    test('applies a newer OCR update decoding base64 ocr_text_gz', () async {
      await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload('att-1', docId: docId, hlc: _hlc1),
          _hlc1,
        ),
      ]);

      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload(
            'att-1',
            docId: docId,
            ocrStatus: 'done',
            quality: 87,
            ocrTextGzB64: _b64Gz('распознанный текст'),
            hlc: _hlc2,
          ),
          _hlc2,
        ),
      ]);
      expect(res.appliedCount, 1);
      expect(res.conflictCount, 0);
      final row = await readAttachment('att-1');
      expect(row.ocrStatus, 'done');
      expect(row.ocrQualityScore, 87);
      expect(row.ocrTextGz, isNotNull);
      final text = utf8.decode(gzip.decode(row.ocrTextGz!));
      expect(text, 'распознанный текст');
      expect(row.hlcUpdatedAt, _hlc2);
    });

    test(
      'does not overwrite with a stale HLC and keeps conflicts JSON-safe',
      () async {
        await _apply(t, engine, [
          _entry(
            'attachment',
            'att-1',
            _attPayload(
              'att-1',
              docId: docId,
              ocrStatus: 'done',
              quality: 90,
              ocrTextGzB64: _b64Gz('новый текст'),
              hlc: _hlc2,
            ),
            _hlc2,
          ),
        ]);

        final res = await _apply(t, engine, [
          _entry(
            'attachment',
            'att-1',
            _attPayload(
              'att-1',
              docId: docId,
              ocrStatus: 'failed',
              quality: 10,
              ocrTextGzB64: _b64Gz('старый текст'),
              hlc: _hlcOld,
            ),
            _hlcOld,
          ),
        ]);
        expect(res.appliedCount, 0);
        expect(res.conflictCount, 1);
        final row = await readAttachment('att-1');
        expect(row.ocrStatus, 'done');
        expect(row.ocrQualityScore, 90);
        expect(utf8.decode(gzip.decode(row.ocrTextGz!)), 'новый текст');
        expect(row.hlcUpdatedAt, _hlc2);
        // Conflict payload must be serialisable even though it contains blob bytes.
        final conflicts = await t.db.select(t.db.syncConflicts).get();
        expect(conflicts, hasLength(1));
        expect(
          () => jsonDecode(conflicts.single.localValueJson ?? ''),
          returnsNormally,
        );
        final localConflict = jsonDecode(
          conflicts.single.localValueJson ?? '',
        ) as Map<String, dynamic>;
        expect(localConflict.containsKey('local_state'), isFalse);
        expect(
          () => jsonDecode(conflicts.single.remoteValueJson ?? ''),
          returnsNormally,
        );
      },
    );

    test('applies role and action_item_id changes via LWW', () async {
      final item = await t.repo.addActionItem(
        docId,
        description: 'Пункт',
        dueDate: DateTime(2026, 7, 1),
      );
      await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload('att-1', docId: docId, hlc: _hlc1),
          _hlc1,
        ),
      ]);

      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload(
            'att-1',
            docId: docId,
            role: 'response',
            actionItemId: item.id,
            sortOrder: 3,
            hlc: _hlc2,
          ),
          _hlc2,
        ),
      ]);
      expect(res.appliedCount, 1);
      var row = await readAttachment('att-1');
      expect(row.role, 'response');
      expect(row.actionItemId, item.id);
      expect(row.sortOrder, 3);

      final cleared = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload(
            'att-1',
            docId: docId,
            role: 'receipt',
            actionItemId: null,
            sortOrder: 3,
            hlc: _hlc3,
          ),
          _hlc3,
        ),
      ]);
      expect(cleared.appliedCount, 1);
      row = await readAttachment('att-1');
      expect(row.role, 'receipt');
      expect(row.actionItemId, isNull);
    });

    test('preserves local_state on remote update', () async {
      await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload(
            'att-1',
            docId: docId,
            localState: 'available',
            hlc: _hlc1,
          ),
          _hlc1,
        ),
      ]);
      // The download policy is device-local: e.g. this device only has metadata.
      await t.db.customStatement(
        "UPDATE attachments SET local_state = 'missing' WHERE id = ?",
        ['att-1'],
      );

      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload(
            'att-1',
            docId: docId,
            localState: 'available',
            role: 'response',
            hlc: _hlc2,
          ),
          _hlc2,
        ),
      ]);
      expect(res.appliedCount, 1);
      final row = await readAttachment('att-1');
      expect(row.localState, 'missing');
      expect(row.role, 'response');
    });

    test(
      'applies operation delete even when payload is_deleted is 0',
      () async {
        await _apply(t, engine, [
          _entry(
            'attachment',
            'att-1',
            _attPayload(
              'att-1',
              docId: docId,
              localState: 'available',
              hlc: _hlc1,
            ),
            _hlc1,
          ),
        ]);
        await t.db.customStatement(
          "UPDATE attachments SET local_state = 'missing' WHERE id = ?",
          ['att-1'],
        );

        final res = await _apply(t, engine, [
          _entry(
            'attachment',
            'att-1',
            _attPayload(
              'att-1',
              docId: docId,
              isDeleted: 0,
              deletedAt: null,
              localState: 'available',
              hlc: _hlc2,
            ),
            _hlc2,
            operation: 'delete',
          ),
        ]);
        expect(res.appliedCount, 1);
        final row = await readAttachment('att-1');
        expect(row.isDeleted, 1);
        expect(row.localState, 'missing');
      },
    );

    test('inserts a tombstone when a delete arrives before the row', () async {
      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-tomb',
          _attPayload(
            'att-tomb',
            docId: docId,
            isDeleted: 0,
            deletedAt: null,
            hlc: _hlc2,
          ),
          _hlc2,
          operation: 'delete',
        ),
      ]);
      expect(res.appliedCount, 1);
      final row = await readAttachment('att-tomb');
      expect(row.isDeleted, 1);
    });

    test('repeated and older deletes are no-ops', () async {
      await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload('att-1', docId: docId, hlc: _hlc1),
          _hlc1,
        ),
      ]);
      final deletePayload = _attPayload(
        'att-1',
        docId: docId,
        isDeleted: 0,
        hlc: _hlc2,
      );
      final first = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          deletePayload,
          _hlc2,
          operation: 'delete',
        ),
      ]);
      expect(first.appliedCount, 1);
      expect((await readAttachment('att-1')).isDeleted, 1);

      // Same delete again (same HLC) and an older stale delete.
      final repeated = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          deletePayload,
          _hlc2,
          operation: 'delete',
        ),
      ]);
      expect(repeated.appliedCount, 0);

      final older = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-1',
          _attPayload('att-1', docId: docId, isDeleted: 0, hlc: _hlc1),
          _hlcOld,
          operation: 'delete',
        ),
      ]);
      expect(older.appliedCount, 0);
      final row = await readAttachment('att-1');
      expect(row.isDeleted, 1);
      expect(row.hlcUpdatedAt, _hlc2);
    });
  });

  group('delete operation and append-only audit', () {
    test(
      'generic entity delete operation tombstones a row with is_deleted 0',
      () async {
        await _apply(t, engine, [
          _entry('tag', 'tag-1', {
            'id': 'tag-1',
            'name': 'Важное',
            'color_hex': null,
            'is_deleted': 0,
            'hlc_updated_at': _hlc1,
            'origin_device_id': _remoteDevice,
          }, _hlc1),
        ]);

        final res = await _apply(t, engine, [
          _entry(
            'tag',
            'tag-1',
            {
              'id': 'tag-1',
              'name': 'Важное',
              'color_hex': null,
              'is_deleted': 0,
              'hlc_updated_at': _hlc2,
              'origin_device_id': _remoteDevice,
            },
            _hlc2,
            operation: 'delete',
          ),
        ]);
        expect(res.appliedCount, 1);
        final tag = await (t.db.select(
          t.db.tags,
        )..where((x) => x.id.equals('tag-1'))).getSingle();
        expect(tag.isDeleted, 1);
      },
    );

    test('audit_log stays append-only and inserts new rows', () async {
      Map<String, dynamic> auditPayload(String event, String hlc) => {
        'id': 'audit-1',
        'document_id': docId,
        'action_item_id': null,
        'event_type': event,
        'payload_json': '{}',
        'hlc_updated_at': hlc,
        'origin_device_id': _remoteDevice,
        'created_at': 1000,
      };

      final first = await _apply(t, engine, [
        _entry('audit', 'audit-1', auditPayload('created', _hlc1), _hlc1),
      ]);
      expect(first.appliedCount, 1);

      final overwrite = await _apply(t, engine, [
        _entry('audit', 'audit-1', auditPayload('updated', _hlc2), _hlc2),
      ]);
      expect(overwrite.appliedCount, 0);
      expect(overwrite.conflictCount, 0);
      final row = await (t.db.select(
        t.db.auditEntries,
      )..where((x) => x.id.equals('audit-1'))).getSingle();
      expect(row.eventType, 'created');

      final second = await _apply(t, engine, [
        _entry(
          'audit',
          'audit-2',
          auditPayload('updated', _hlc3)..['id'] = 'audit-2',
          _hlc3,
        ),
      ]);
      expect(second.appliedCount, 1);
      final rows = await t.db.select(t.db.auditEntries).get();
      expect(rows.map((e) => e.id), containsAll(['audit-1', 'audit-2']));
    });

    test(
      'tombstone insert falls back to entity_id when payload has no PK',
      () async {
        final payload = _attPayload(
          'unused',
          docId: docId,
          isDeleted: 0,
          deletedAt: null,
          hlc: _hlc2,
        )..remove('id');
        final res = await _apply(t, engine, [
          _entry(
            'attachment',
            'att-from-entity-id',
            payload,
            _hlc2,
            operation: 'delete',
          ),
        ]);
        expect(res.appliedCount, 1);
        final row = await readAttachment('att-from-entity-id');
        expect(row.isDeleted, 1);
        expect(row.deletedAt, isNotNull);
      },
    );

    test(
      'malformed minimal delete payload does not abort the merge batch',
      () async {
        final res = await _apply(t, engine, [
          _entry(
            'attachment',
            'att-minimal',
            const {},
            _hlc1,
            operation: 'delete',
          ),
          _entry(
            'attachment',
            'att-good',
            _attPayload('att-good', docId: docId, hlc: _hlc2),
            _hlc2,
          ),
        ]);
        expect(res.appliedCount, 1);
        final good = await readAttachment('att-good');
        expect(good.documentId, docId);
      },
    );

    test('corrupt base64 ocr_text_gz does not abort the merge batch', () async {
      final res = await _apply(t, engine, [
        _entry(
          'attachment',
          'att-bad-b64',
          _attPayload(
            'att-bad-b64',
            docId: docId,
            ocrTextGzB64: '!!!not-base64!!!',
            hlc: _hlc1,
          ),
          _hlc1,
        ),
        _entry(
          'attachment',
          'att-good-2',
          _attPayload('att-good-2', docId: docId, hlc: _hlc2),
          _hlc2,
        ),
      ]);
      expect(res.appliedCount, 2);
      final bad = await readAttachment('att-bad-b64');
      expect(bad.ocrTextGz, isNull);
    });

    test(
      'stale upsert does not resurrect a row after a local purge tombstone',
      () async {
        final victim = await t.repo.createDocument(
          const DocumentDraft(title: 'Purgeme'),
        );
        final added = await t.repo.addAttachmentBytes(
          victim.id,
          Uint8List.fromList([7, 8, 9]),
          filename: 'scan.bin',
        );
        final attId = added.attachment!.id;
        final oldPayload = _attPayload(attId, docId: victim.id, hlc: _hlcOld);
        await t.repo.softDeleteDocument(victim.id);
        await t.repo.purgeDocument(victim.id);
        // Make sure the tombstone timestamp is newer than the stale upsert.
        await t.db.customStatement(
          "UPDATE sync_changelog SET hlc_ts = ? WHERE entity_type = 'attachment' AND entity_id = ? AND operation = 'delete'",
          [_hlc3, attId],
        );

        final res = await _apply(t, engine, [
          _entry('attachment', attId, oldPayload, _hlcOld),
        ]);
        expect(res.appliedCount, 0);
        final rows = await (t.db.select(
          t.db.attachments,
        )..where((a) => a.id.equals(attId))).get();
        expect(rows, isEmpty);
      },
    );
  });
}
