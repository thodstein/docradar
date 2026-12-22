import 'dart:convert';

import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/utils/dr_date.dart';
import 'package:docradar/data/document_repository.dart';
import 'package:docradar/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/repo_harness.dart';

void main() {
  test(
    'pinned document state uses synced presets without schema changes',
    () async {
      final t = await openTestRepo(name: 'pins');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Pinned regulation', dueDate: null),
      );
      expect(await t.repo.pinnedDocumentIds(), isEmpty);
      expect(await t.repo.togglePinnedDocument(doc.id), isTrue);
      expect(await t.repo.isDocumentPinned(doc.id), isTrue);
      expect(
        (await t.repo.savedPresets(VaultRepository.pinnedPresetType)).length,
        1,
      );
      final changes = await t.repo.db.select(t.repo.db.syncChangelogs).get();
      expect(
        changes.any(
          (c) =>
              c.entityType == 'preset' &&
              c.operation == 'upsert' &&
              c.payloadJson.contains('pinned_document'),
        ),
        isTrue,
      );

      expect(await t.repo.togglePinnedDocument(doc.id), isFalse);
      expect(await t.repo.pinnedDocumentIds(), isEmpty);
      expect(
        await t.repo.savedPresets(VaultRepository.pinnedPresetType),
        isEmpty,
      );
    },
  );

  test(
    'duplicate and new version preserve custom fields and custody data',
    () async {
      final t = await openTestRepo(name: 'versions');
      addTearDown(t.dispose);
      final given = DateTime(2026, 11, 1);
      final returnDue = DateTime(2026, 12, 1);
      final original = await t.repo.createDocument(
        DocumentDraft(
          title: 'Lease agreement',
          dueDate: DateTime(2027, 1, 10),
          customFields: const {'inn': '7701234567', 'vin': 'X123', 'extra': 42},
          custodyStatus: 'handed_out',
          custodyHolder: 'Ivanov I.I.',
          custodyGivenAt: given,
          custodyReturnDue: returnDue,
          tags: const ['contract'],
        ),
      );

      final copy = await t.repo.duplicateDocument(original.id);
      expect(copy.title, contains('копия'));
      expect(msToDate(copy.doc.custodyGivenAt), given);
      expect(msToDate(copy.doc.custodyReturnDue), returnDue);
      expect(copy.doc.custodyHolder, 'Ivanov I.I.');
      expect(copy.doc.customFieldsJson, contains('7701234567'));
      expect(copy.doc.customFieldsJson, contains('"extra":42'));

      final next = await t.repo.createNewVersion(
        original.id,
        newIssueDate: DateTime(2027, 1, 1),
        newDueDate: DateTime(2027, 2, 1),
      );
      expect(next.doc.parentVersionId, original.id);
      expect(next.doc.custodyStatus, 'handed_out');
      expect(next.doc.custodyHolder, 'Ivanov I.I.');
      expect(msToDate(next.doc.custodyGivenAt), given);
      expect(msToDate(next.doc.custodyReturnDue), returnDue);
      expect(next.doc.customFieldsJson, contains('7701234567'));
      expect(next.tags.map((e) => e.name), contains('contract'));
      expect(msToDate(next.doc.issueDate), DateTime(2027, 1, 1));
      expect(msToDate(next.doc.dueDate), DateTime(2027, 2, 1));
      final old = await t.repo.loadView(original.id);
      expect(old!.status, TrafficStatus.archived);
    },
  );

  test(
    'purgeDocument emits sync tombstones and clears dossier links',
    () async {
      final t = await openTestRepo(name: 'purge');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'To purge', tags: ['temporary']),
      );
      final other = await t.repo.createDocument(
        const DocumentDraft(title: 'Related'),
      );
      final link = await t.repo.addLink(
        sourceDocId: doc.id,
        targetDocId: other.id,
        linkType: 'related',
      );
      final dossier = await t.repo.createDossier(name: 'Dossier');
      final req = await t.repo.addRequirement(dossier.id, 'Linked item');
      await t.repo.updateRequirement(req.id, linkedDocumentId: doc.id);
      expect(
        (await t.repo.requirementsFor(dossier.id)).first.linkedDocumentId,
        doc.id,
      );
      await t.repo.addComment(doc.id, 'comment');

      await t.repo.purgeDocument(doc.id);

      final changes = await t.repo.db.select(t.repo.db.syncChangelogs).get();
      final tagDelete = changes.where(
        (c) =>
            c.entityType == 'document_tag' &&
            c.entityId.startsWith('${doc.id}|'),
      );
      expect(tagDelete, isNotEmpty);
      expect(tagDelete.last.operation, 'delete');
      final linkDelete = changes.where(
        (c) => c.entityType == 'link' && c.entityId == link.id,
      );
      expect(linkDelete, isNotEmpty);
      expect(linkDelete.last.operation, 'delete');
      final reqChange = changes
          .where((c) => c.entityType == 'dossier_req' && c.entityId == req.id)
          .toList();
      expect(
        reqChange,
        isNotEmpty,
        reason: changes
            .map((c) => '${c.entityType}|${c.entityId}|${c.operation}')
            .join('\n'),
      );
      final payload =
          jsonDecode(reqChange.last.payloadJson) as Map<String, dynamic>;
      expect(payload['linked_document_id'], isNull);

      expect(await t.repo.loadView(doc.id), isNull);
      expect(await t.repo.requirementsFor(dossier.id), hasLength(1));
      expect(
        (await t.repo.requirementsFor(dossier.id)).first.linkedDocumentId,
        isNull,
      );
      final allLinks = await t.repo.loadView(other.id);
      expect(
        allLinks!.links.where((l) => l.id == link.id && l.isDeleted == 0),
        isEmpty,
      );
    },
  );
}
