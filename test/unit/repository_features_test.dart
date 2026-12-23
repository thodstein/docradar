import 'dart:convert';

import 'package:docradar/core/calendar/recurrence_rule.dart';
import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/utils/dr_date.dart';
import 'package:docradar/data/document_repository.dart';
import 'package:docradar/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' as d;

import '../support/repo_harness.dart';

void main() {
  group('schema & defaults', () {
    test(
      'schema version is 5 and all spec indexes + FTS table exist',
      () async {
        final t = await openTestRepo();
        addTearDown(t.dispose);
        expect(t.db.schemaVersion, 5);
        final rows = await t.db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type IN ('table','index')",
            )
            .get();
        final names = rows.map((r) => r.data['name'].toString()).toSet();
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
          'idx_docs_cost_due',
          'idx_att_parent',
          'idx_web_sessions_seen',
        ]) {
          expect(names, contains(idx), reason: 'missing index $idx');
        }
        expect(names, contains('search_fts'));
        final tables = await t.db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get();
        final tableNames = tables.map((r) => r.data['name'].toString()).toSet();
        for (final table in const [
          'workspaces',
          'documents',
          'action_items',
          'attachments',
          'tags',
          'document_tags',
          'document_links',
          'dossiers',
          'dossier_requirements',
          'audit_log',
          'saved_presets',
          'paired_devices',
          'sync_changelog',
          'sync_blob_queue',
          'sync_conflicts',
          'web_sessions',
        ]) {
          expect(tableNames, contains(table));
        }
      },
    );

    test(
      'ensureDefaultWorkspaces creates Личное / Работа / Семья once',
      () async {
        final t = await openTestRepo(defaults: false);
        addTearDown(t.dispose);
        await t.repo.ensureDefaultWorkspaces();
        final ws = await t.repo.workspaces();
        expect(ws.map((w) => w.name).toList(), ['Личное', 'Работа', 'Семья']);
        await t.repo.ensureDefaultWorkspaces();
        expect((await t.repo.workspaces()).length, 3);
      },
    );
  });

  group('search & filter operators', () {
    late TestRepo t;
    late DocumentView passport;
    late DocumentView prescription;
    late DocumentView letter;

    setUp(() async {
      t = await openTestRepo(now: () => DateTime(2026, 6, 1, 12));
      t.repo.todayProvider = () => DateTime(2026, 6, 1);
      passport = await t.repo.createDocument(
        DocumentDraft(
          title: 'Загранпаспорт',
          docType: 'standard',
          ownerName: 'Иванов Иван',
          docNumber: '75 1234567',
          issueDate: DateTime(2022, 5, 6),
          dueDate: DateTime(2026, 5, 20), // overdue relative to 2026-06-01
          tags: const ['Семья'],
          bufferDays: const [60, 30, 7, 1],
        ),
      );
      prescription = await t.repo.createDocument(
        DocumentDraft(
          title: 'Предписание ГИТ',
          docType: 'prescription',
          ownerName: 'Петров Пётр',
          category: 'Охрана труда',
          dueDate: DateTime(2026, 6, 10), // warning
          bufferDays: const [60, 30, 7, 1],
        ),
      );
      letter = await t.repo.createDocument(
        DocumentDraft(
          title: 'Письмо от контрагента',
          docType: 'correspondence',
          ownerName: 'Сидоров',
          dueDate: DateTime(2026, 8, 1), // later
          bufferDays: const [60, 30, 7, 1],
        ),
      );
    });

    tearDown(() async => t.dispose());

    test(
      'FTS / free text returns matching documents, not the inverse',
      () async {
        final views = await t.repo.loadAllViews();
        final found = await t.repo.filterViews(
          views,
          const DocumentFilter(query: 'паспорт', sort: 'title'),
        );
        expect(found.map((v) => v.id), contains(passport.id));
        expect(found.map((v) => v.id), isNot(contains(prescription.id)));
        expect(found.map((v) => v.id), isNot(contains(letter.id)));

        final found2 = await t.repo.filterViews(
          views,
          const DocumentFilter(query: 'гит предписание', sort: 'title'),
        );
        expect(found2.map((v) => v.id), contains(prescription.id));
        expect(found2.map((v) => v.id), isNot(contains(passport.id)));

        // Substring fallback (not tokenized by FTS) must still work.
        final found3 = await t.repo.filterViews(
          views,
          const DocumentFilter(query: 'контрагент', sort: 'title'),
        );
        expect(found3.map((v) => v.id), [letter.id]);
      },
    );

    test('status / owner / tag / type / due / noproof operators', () async {
      final views = await t.repo.loadAllViews();

      expect(passport.status, TrafficStatus.overdue);
      expect(prescription.status, TrafficStatus.warning);

      final overdue = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'статус:просрочено'),
      );
      expect(overdue.map((v) => v.id), [passport.id]);

      final owner = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'owner:иванов'),
      );
      expect(owner.map((v) => v.id), [passport.id]);

      // 'ё' and 'е' are treated as equal.
      final ownerYo = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'владелец:петров петр'),
      );
      expect(ownerYo.map((v) => v.id), [prescription.id]);

      final tag = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'tag:семья'),
      );
      expect(tag.map((v) => v.id), [passport.id]);

      final type = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'type:prescription'),
      );
      expect(type.map((v) => v.id), [prescription.id]);

      final dueOverdue = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'due:<=0d'),
      );
      expect(dueOverdue.map((v) => v.id), [passport.id]);

      final dueSoon = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'срок:<30d'),
      );
      expect(
        dueSoon.map((v) => v.id),
        containsAll([passport.id, prescription.id]),
      );
      expect(dueSoon.map((v) => v.id), isNot(contains(letter.id)));

      // No document has proof attachments yet.
      final noProof = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'noproof:true'),
      );
      expect(noProof.map((v) => v.id).toSet(), {
        passport.id,
        prescription.id,
        letter.id,
      });
    });

    test('unknown prefix is treated as plain text', () async {
      final views = await t.repo.loadAllViews();
      final res = await t.repo.filterViews(
        views,
        const DocumentFilter(query: 'foo:бар'),
      );
      expect(res, isEmpty);
    });
  });

  group('90-day trash', () {
    test('TrashPolicy retention is 90 days and purge removes expired tombstones + blobs', () async {
      expect(TrashPolicy.retentionDays, 90);
      var current = DateTime(2026, 1, 1, 10);
      final t = await openTestRepo(now: () => current);
      addTearDown(t.dispose);

      final oldDoc = await t.repo.createDocument(
        const DocumentDraft(title: 'Старый', dueDate: null),
      );
      final freshDoc = await t.repo.createDocument(
        const DocumentDraft(title: 'Свежий', dueDate: null),
      );
      final src = await writeTempFile(
        t.dir,
        'old.txt',
        utf8.encode('old file content'),
      );
      final added = await t.repo.addAttachmentBytes(
        oldDoc.id,
        await src.readAsBytes(),
        filename: 'old.txt',
      );
      final blobUuid = added.attachment!.blobUuid;
      expect(t.blobs.exists(blobUuid), isTrue);

      await t.repo.softDeleteDocument(oldDoc.id);
      expect((await t.repo.loadTrash()).map((v) => v.id), [oldDoc.id]);

      // Just under 90 days: nothing is purged.
      current = current.add(const Duration(days: 89));
      await t.repo.softDeleteDocument(freshDoc.id);
      expect(await t.repo.purgeExpiredTrash(), 0);
      expect(await t.repo.loadView(oldDoc.id), isNotNull);

      // Restore the fresh doc immediately so only the old one is expired later.
      await t.repo.restoreDocument(freshDoc.id);

      current = current.add(const Duration(days: 2));
      expect(await t.repo.purgeExpiredTrash(), 1);
      expect(await t.repo.loadView(oldDoc.id), isNull);
      expect(
        t.blobs.exists(blobUuid),
        isFalse,
        reason: 'orphan blob purged with document',
      );
      expect(await t.repo.loadView(freshDoc.id), isNotNull);

      // A tombstone changelog entry remains so other devices purge their copy.
      final tomb = await t.db
          .customSelect(
            "SELECT * FROM sync_changelog WHERE entity_id = ? AND operation = 'delete' ORDER BY seq_id DESC LIMIT 1",
            variables: [d.Variable(oldDoc.id)],
          )
          .get();
      expect(tomb, hasLength(1));
    });
  });

  group('parseBulkActionItems & bulk add', () {
    test('parses numbered, dotted, п./№ prefixed and plain/bulleted lines', () {
      const raw = '''
1. Провести инструктаж
1.2. Устранить нарушение освещения
п. 3 Оформить журнал
№ 4 Предоставить акт
- Дополнительный пункт
• Ещё один

''';
      final parsed = parseBulkActionItems(raw);
      expect(parsed.map((e) => e.itemNumber).toList(), [
        '1',
        '1.2',
        '3',
        '4',
        null,
        null,
      ]);
      expect(parsed.map((e) => e.description).toList(), [
        'Провести инструктаж',
        'Устранить нарушение освещения',
        'Оформить журнал',
        'Предоставить акт',
        'Дополнительный пункт',
        'Ещё один',
      ]);
    });

    test('addActionItemsBulk creates items with parsed numbers', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Предписание', docType: 'prescription'),
      );
      final added = await t.repo.addActionItemsBulk(
        doc.id,
        '1. Первый пункт\n2. Второй пункт',
        defaultDue: DateTime(2026, 7, 1),
        assignee: 'Иванов',
      );
      expect(added, hasLength(2));
      expect(added.map((a) => a.itemNumber).toList(), ['1', '2']);
      expect(added.every((a) => a.assignee == 'Иванов'), isTrue);
      final view = (await t.repo.loadView(doc.id))!;
      expect(view.actionItems, hasLength(2));
    });
  });

  group('action item operations', () {
    test(
      'extend deadline keeps original date, attaches proof, writes audit',
      () async {
        final t = await openTestRepo();
        addTearDown(t.dispose);
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Предписание', docType: 'prescription'),
        );
        final item = await t.repo.addActionItem(
          doc.id,
          description: 'Устранить нарушение',
          dueDate: DateTime(2026, 7, 1),
        );
        final proof = await writeTempFile(
          t.dir,
          'ходатайство.txt',
          utf8.encode('ходатайство о продлении'),
        );

        await t.repo.extendActionItemDeadline(
          item.id,
          DateTime(2026, 8, 1),
          reason: 'Закупка оборудования',
          proofFile: proof,
        );

        final view = (await t.repo.loadView(doc.id))!;
        final updated = view.actionItems.firstWhere((a) => a.id == item.id);
        expect(msToDate(updated.dueDate), DateTime(2026, 8, 1));
        expect(msToDate(updated.originalDueDate), DateTime(2026, 7, 1));
        expect(
          updated.originalDueDate,
          item.originalDueDate,
          reason: 'original date preserved',
        );
        final proofs = view.attachments
            .where((a) => a.role == 'proof' && a.actionItemId == item.id)
            .toList();
        expect(proofs, hasLength(1));
        expect(proofs.first.originalFilename, 'ходатайство.txt');

        final audit = await t.repo.auditFor(doc.id);
        final ext = audit
            .where((e) => e.eventType == 'deadline_extended')
            .toList();
        expect(ext, hasLength(1));
        final payload =
            jsonDecode(ext.first.payloadJson) as Map<String, dynamic>;
        expect(payload['reason'], 'Закупка оборудования');
        expect(payload['from'], '2026-07-01');
        expect(payload['to'], '2026-08-01');
      },
    );

    test('addProofToActionItem and delete/restore action item', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Предписание', docType: 'prescription'),
      );
      final item = await t.repo.addActionItem(
        doc.id,
        description: 'Пункт',
        dueDate: DateTime(2026, 7, 1),
      );
      final photo = await writeTempFile(
        t.dir,
        'акт.txt',
        utf8.encode('акт выполненных работ'),
      );
      final r = await t.repo.addProofToActionItem(
        doc.id,
        item.id,
        photo,
        filename: 'акт.txt',
      );
      expect(r.attachment!.role, 'proof');
      expect(r.attachment!.actionItemId, item.id);

      await t.repo.setActionItemStatus(item.id, 'done');
      await t.repo.deleteActionItem(item.id);
      expect(
        (await t.repo.loadView(doc.id))!.actionItems
            .where((a) => a.id == item.id),
        isEmpty,
      );
      await t.repo.restoreActionItem(item.id);
      final restored = (await t.repo.loadView(doc.id))!.actionItems
          .firstWhere((a) => a.id == item.id);
      expect(restored.isDeleted, 0);
      expect(restored.status, 'done');
    });
  });

  group('correspondence closure', () {
    test('closeCorrespondence stores outgoing number, roles, done status and audit', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        DocumentDraft(
          title: 'Входящее письмо',
          docType: 'correspondence',
          dueDate: DateTime(2026, 6, 20),
        ),
      );
      final response = await writeTempFile(
        t.dir,
        'ответ.txt',
        utf8.encode('текст ответа'),
      );
      final receipt = await writeTempFile(
        t.dir,
        'квитанция.txt',
        utf8.encode('квитанция об отправке'),
      );

      final view = await t.repo.closeCorrespondence(
        doc.id,
        outgoingNumber: 'Исх-№ 15/2',
        sentDate: DateTime(2026, 6, 5),
        method: 'ЭДО',
        trackNumber: 'TRK-1',
        responseFile: response,
        receiptFile: receipt,
        comment: 'Отправлено через Диадок',
      );

      expect(view.status, TrafficStatus.done);
      expect(view.doc.statusOverride, 'done');
      expect(view.doc.externalNumber, 'Исх-№ 15/2');
      expect(view.attachments.map((a) => a.role).toSet(), {
        'response',
        'receipt',
      });
      final audit = await t.repo.auditFor(doc.id);
      final closed = audit.where((e) => e.eventType == 'closed').toList();
      expect(closed, hasLength(1));
      final payload =
          jsonDecode(closed.first.payloadJson) as Map<String, dynamic>;
      expect(payload['outgoing_number'], 'Исх-№ 15/2');
      expect(payload['sent_date'], '2026-06-05');
      expect(payload['method'], 'ЭДО');
      expect(payload['track_number'], 'TRK-1');
    });
  });

  group('recurrence', () {
    test('UNTIL (YYYYMMDD) and BYMONTH are parsed; nextOccurrence returns null past UNTIL', () {
      final rule = RecurrenceRule.parse(
        'FREQ=YEARLY;BYMONTH=3;BYMONTHDAY=15;UNTIL=20280315',
      );
      expect(rule.freq, 'YEARLY');
      expect(rule.byMonth, 3);
      expect(rule.byMonthDay, 15);
      expect(rule.until, DateTime(2028, 3, 15));
      expect(rule.nextOccurrence(DateTime(2027, 3, 15)), DateTime(2028, 3, 15));
      expect(rule.nextOccurrence(DateTime(2028, 3, 15)), isNull);
      expect(rule.nextOccurrence(DateTime(2029, 3, 15)), isNull);

      final monthly = RecurrenceRule.parse(
        'FREQ=MONTHLY;INTERVAL=1;BYMONTHDAY=15',
      );
      expect(
        monthly.nextOccurrence(DateTime(2026, 1, 15)),
        DateTime(2026, 2, 15),
      );
      // 31st day clamps to the last day of a short month.
      final monthly31 = RecurrenceRule.parse('FREQ=MONTHLY;BYMONTHDAY=31');
      expect(
        monthly31.nextOccurrence(DateTime(2026, 2, 28)),
        DateTime(2026, 3, 31),
      );
    });

    test(
      'completeRecurring moves due date forward and marks done past UNTIL',
      () async {
        final t = await openTestRepo(now: () => DateTime(2026, 3, 10, 9));
        t.repo.todayProvider = () => DateTime(2026, 3, 10);
        addTearDown(t.dispose);

        final doc = await t.repo.createDocument(
          DocumentDraft(
            title: 'Поверка счётчика',
            docType: 'recurring',
            recurrenceRule: 'FREQ=MONTHLY;INTERVAL=1;BYMONTHDAY=15',
            dueDate: DateTime(2026, 3, 15),
          ),
        );
        final proof = await writeTempFile(
          t.dir,
          'поверка.txt',
          utf8.encode('акт поверки'),
        );
        final next = await t.repo.completeRecurring(
          doc.id,
          completedOn: DateTime(2026, 3, 10),
          proofFile: proof,
          note: 'Мастер пришёл',
        );
        expect(msToDate(next.doc.dueDate), DateTime(2026, 4, 15));
        expect(next.doc.statusOverride, isNull);
        expect(next.attachments.where((a) => a.role == 'proof'), hasLength(1));
        final audit = await t.repo.auditFor(doc.id);
        final rec = audit
            .where((e) => e.eventType == 'recurring_done')
            .toList();
        expect(rec, hasLength(1));
        final payload =
            jsonDecode(rec.first.payloadJson) as Map<String, dynamic>;
        expect(payload['previous_due'], '2026-03-15');
        expect(payload['next_due'], '2026-04-15');

        // With UNTIL already passed the next completion closes the card.
        final bounded = await t.repo.createDocument(
          DocumentDraft(
            title: 'Ограниченная',
            docType: 'recurring',
            recurrenceRule: 'FREQ=MONTHLY;BYMONTHDAY=15;UNTIL=20260401',
            dueDate: DateTime(2026, 3, 15),
          ),
        );
        final closed = await t.repo.completeRecurring(
          bounded.id,
          completedOn: DateTime(2026, 3, 10),
        );
        expect(closed.doc.statusOverride, 'done');
        expect(msToDate(closed.doc.dueDate), DateTime(2026, 3, 15));
      },
    );
  });

  group('logical duplicates', () {
    test('finds docs with same number and issue date, ignores others and excluded id', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final a = await t.repo.createDocument(
        DocumentDraft(
          title: 'Предписание 1',
          docType: 'prescription',
          docNumber: '77-А',
          issueDate: DateTime(2026, 3, 2),
        ),
      );
      final b = await t.repo.createDocument(
        DocumentDraft(
          title: 'Предписание 2',
          docType: 'prescription',
          docNumber: ' 77-а ',
          issueDate: DateTime(2026, 3, 2),
        ),
      );
      await t.repo.createDocument(
        DocumentDraft(
          title: 'Другая дата',
          docType: 'prescription',
          docNumber: '77-А',
          issueDate: DateTime(2025, 3, 2),
        ),
      );
      final dup = await t.repo.findLogicalDuplicates(
        docNumber: '77-А',
        issueDate: DateTime(2026, 3, 2),
      );
      expect(dup.map((v) => v.id).toSet(), {a.id, b.id});
      final dupExcluded = await t.repo.findLogicalDuplicates(
        docNumber: '77-А',
        issueDate: DateTime(2026, 3, 2),
        excludeId: a.id,
      );
      expect(dupExcluded.map((v) => v.id), [b.id]);
      expect(await t.repo.findLogicalDuplicates(docNumber: '   '), isEmpty);
    });
  });

  group('attachments', () {
    test(
      'dedupe by sha256, share across documents, keep blob while referenced',
      () async {
        final t = await openTestRepo();
        addTearDown(t.dispose);
        final d1 = await t.repo.createDocument(
          const DocumentDraft(title: 'Документ 1'),
        );
        final d2 = await t.repo.createDocument(
          const DocumentDraft(title: 'Документ 2'),
        );
        final bytes = utf8.encode('уникальное содержимое вложения');

        final first = await t.repo.addAttachmentBytes(
          d1.id,
          bytes,
          filename: 'скан.txt',
        );
        expect(first.attachment, isNotNull);
        final blobUuid = first.attachment!.blobUuid;
        expect(t.blobs.exists(blobUuid), isTrue);

        // Same bytes in the same document => duplicate detected.
        final again = await t.repo.addAttachmentBytes(
          d1.id,
          bytes,
          filename: 'скан-копия.txt',
        );
        expect(again.duplicateAttachment?.id, first.attachment!.id);
        expect(again.attachment, isNull);

        // Sharing into another document references the same blob.
        await t.repo.addExistingAttachmentToDocument(
          d2.id,
          first.attachment!.id,
          role: 'copy',
        );
        final v2 = (await t.repo.loadView(d2.id))!;
        final shared = v2.attachments.firstWhere((a) => a.blobUuid == blobUuid);
        expect(shared.role, 'copy');
        expect(shared.id, isNot(first.attachment!.id));

        // Deleting the first document keeps the blob because d2 still references it.
        await t.repo.softDeleteDocument(d1.id);
        await t.repo.purgeDocument(d1.id);
        expect(t.blobs.exists(blobUuid), isTrue);
        expect(
          (await t.repo.loadView(d2.id))!.attachments.map((a) => a.blobUuid),
          contains(blobUuid),
        );

        // Deleting the attachment in d2 removes the now-unreferenced blob.
        await t.repo.removeAttachment(shared.id);
        expect(t.blobs.exists(blobUuid), isFalse);
      },
    );
  });

  group('saved presets compatibility', () {
    test(
      'view_filter returns legacy registry rows; other types stay separate',
      () async {
        final t = await openTestRepo();
        addTearDown(t.dispose);
        final now = DateTime.now().millisecondsSinceEpoch;
        Future<void> insert(String id, String type) => t.db
            .into(t.db.savedPresets)
            .insert(
              SavedPresetsCompanion.insert(
                id: id,
                presetType: type,
                name: id,
                configJson: '{}',
                hlcUpdatedAt: 'hlc-$id',
                originDeviceId: 'device-test-0001',
                updatedAt: now,
              ),
            );
        await insert('legacy', 'registry');
        await insert('modern', 'view_filter');
        await insert('bundle', 'export_bundle');

        final viewFilters = await t.repo.savedPresets('view_filter');
        expect(viewFilters.map((p) => p.id).toSet(), {'legacy', 'modern'});
        final bundles = await t.repo.savedPresets('export_bundle');
        expect(bundles.map((p) => p.id), ['bundle']);
        expect((await t.repo.savedPresets()).length, 3);
      },
    );
  });

  group('global audit journal', () {
    test('recentAudit returns events across documents newest first', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final a = await t.repo.createDocument(const DocumentDraft(title: 'A'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final b = await t.repo.createDocument(const DocumentDraft(title: 'B'));
      await t.repo.markDone(b.id);
      await t.repo.softDeleteDocument(a.id);

      final entries = await t.repo.recentAudit(limit: 50);
      expect(entries.length, greaterThanOrEqualTo(3));
      for (var i = 1; i < entries.length; i++) {
        expect(
          entries[i - 1].createdAt,
          greaterThanOrEqualTo(entries[i].createdAt),
        );
      }
      final types = entries.map((e) => e.eventType).toSet();
      expect(types, containsAll(['created', 'status_changed', 'deleted']));
      expect(
        entries.map((e) => e.documentId).toSet(),
        containsAll([a.id, b.id]),
      );
      expect(VaultRepository.auditLabel('deadline_extended'), isNotEmpty);
      expect(VaultRepository.auditLabel('custody_changed'), isNotEmpty);
      expect(VaultRepository.auditLabel('closed'), isNotEmpty);
      expect(VaultRepository.auditLabel('recurring_done'), isNotEmpty);
    });
  });

  group('custody & model helpers', () {
    test('DocumentDraft.copyWith clears custody and keeps statusOverride', () {
      final draft = DocumentDraft(
        title: 'Оригинал',
        custodyStatus: 'issued',
        custodyHolder: 'Иванов',
        custodyGivenAt: DateTime(2026, 5, 1),
        custodyReturnDue: DateTime(2026, 5, 10),
        statusOverride: 'in_progress',
      );
      final cleared = draft.copyWith(clearCustody: true);
      expect(cleared.custodyStatus, 'in_storage');
      expect(cleared.custodyHolder, '');
      expect(cleared.custodyGivenAt, isNull);
      expect(cleared.custodyReturnDue, isNull);
      expect(cleared.statusOverride, 'in_progress');
    });

    test('custody helpers detect handed out and overdue return', () async {
      final t = await openTestRepo(now: () => DateTime(2026, 5, 12, 9));
      addTearDown(t.dispose);
      final created = await t.repo.createDocument(
        DocumentDraft(
          title: 'Оригинал',
          custodyStatus: 'handed_out',
          custodyHolder: 'Петров',
          custodyGivenAt: DateTime(2026, 5, 1),
          custodyReturnDue: DateTime(2026, 5, 10),
        ),
      );
      final view = (await t.repo.loadView(created.id))!;
      expect(view.isHandedOut, isTrue);
      expect(view.custodyReturnDate, DateTime(2026, 5, 10));
      expect(view.isCustodyReturnOverdue(DateTime(2026, 5, 11)), isTrue);
      expect(view.isCustodyReturnOverdue(DateTime(2026, 5, 10)), isFalse);
      expect(view.isCustodyReturnOverdue(DateTime(2026, 5, 9)), isFalse);

      // Changing custody back to storage writes a custody_changed audit entry.
      final back = await t.repo.createDocument(
        const DocumentDraft(title: 'Обычный'),
      );
      final draft = t.repo
          .draftFromView(created)
          .copyWith(custodyStatus: 'in_storage', clearCustody: true);
      await t.repo.updateDocument(created.id, draft);
      final after = (await t.repo.loadView(created.id))!;
      expect(after.isHandedOut, isFalse);
      expect(after.doc.custodyStatus, 'in_storage');
      final audit = await t.repo.auditFor(created.id);
      expect(audit.any((e) => e.eventType == 'custody_changed'), isTrue);
      expect(back.id, isNotEmpty);
      expect(custodyStatusTitle('handed_out'), 'Выдан');
    });
  });
}
