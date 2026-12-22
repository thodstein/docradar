import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/data/document_repository.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/repo_harness.dart';
import '../support/widget_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('tag management', () {
    test('rename, color, usage counts and FTS reindex', () async {
      final t = await openTestRepo(name: 'tags_rename');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Contract', tags: ['alpha', 'beta']),
      );
      final alpha = (await t.repo.allTags()).firstWhere(
        (e) => e.name == 'alpha',
      );
      final colored = await t.repo.updateTagColor(alpha.id, '#ff8800');
      expect(colored.colorHex, '#FF8800');
      await expectLater(
        () => t.repo.updateTagColor(alpha.id, 'orange'),
        throwsA(isA<FormatException>()),
      );
      expect((await t.repo.updateTagColor(alpha.id, null)).colorHex, isNull);

      await t.repo.renameTag(alpha.id, 'gamma');
      final tags = await t.repo.allTags();
      expect(tags.map((e) => e.name), contains('gamma'));
      expect(tags.map((e) => e.name), isNot(contains('alpha')));
      final view = await t.repo.loadView(doc.id);
      expect(view!.tags.map((e) => e.name), containsAll(['gamma', 'beta']));
      final gamma = tags.firstWhere((e) => e.name == 'gamma');
      expect((await t.repo.tagUsageCounts())[gamma.id], 1);
      final fts = await t.db.ftsSearch('gamma');
      expect(fts, contains(doc.id));
      final changes = await t.db.select(t.db.syncChangelogs).get();
      expect(
        changes.any((c) => c.entityType == 'tag' && c.entityId == alpha.id),
        isTrue,
      );
    });

    test(
      'rename collision merges tags, deduplicates links and tombstones source',
      () async {
        final t = await openTestRepo(name: 'tags_merge');
        addTearDown(t.dispose);
        final d1 = await t.repo.createDocument(
          const DocumentDraft(title: 'Doc one', tags: ['old']),
        );
        final d2 = await t.repo.createDocument(
          const DocumentDraft(title: 'Doc two', tags: ['old', 'target']),
        );
        final tags = await t.repo.allTags();
        final oldTag = tags.firstWhere((e) => e.name == 'old');
        final target = tags.firstWhere((e) => e.name == 'target');

        final merged = await t.repo.renameTag(oldTag.id, 'TARGET');
        expect(merged.id, target.id);
        expect(merged.name, 'target');
        final activeTags = await t.repo.allTags();
        expect(activeTags.map((e) => e.name), isNot(contains('old')));
        expect(
          activeTags.where((e) => e.name.toLowerCase() == 'target'),
          hasLength(1),
        );

        final v1 = await t.repo.loadView(d1.id);
        final v2 = await t.repo.loadView(d2.id);
        expect(v1!.tags.map((e) => e.id).toList(), [target.id]);
        expect(v2!.tags.map((e) => e.id).toList(), [target.id]);
        expect((await t.repo.tagUsageCounts())[target.id], 2);

        final changes = await t.db.select(t.db.syncChangelogs).get();
        expect(
          changes.any(
            (c) =>
                c.entityType == 'tag' &&
                c.entityId == oldTag.id &&
                c.operation == 'delete',
          ),
          isTrue,
        );
        expect(
          changes.any(
            (c) =>
                c.entityType == 'document_tag' &&
                c.entityId == '${d1.id}|${oldTag.id}' &&
                c.operation == 'delete',
          ),
          isTrue,
        );
        expect(
          changes.any(
            (c) =>
                c.entityType == 'document_tag' &&
                c.entityId == '${d1.id}|${target.id}',
          ),
          isTrue,
        );
      },
    );

    test('deleteTag removes tag from documents and logs tombstones', () async {
      final t = await openTestRepo(name: 'tags_delete');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Keep doc', tags: ['temporary']),
      );
      final tag = (await t.repo.allTags()).single;
      await t.repo.deleteTag(tag.id);
      expect(await t.repo.allTags(), isEmpty);
      final view = await t.repo.loadView(doc.id);
      expect(view, isNotNull);
      expect(view!.tags, isEmpty);
      final changes = await t.db.select(t.db.syncChangelogs).get();
      expect(
        changes.any(
          (c) =>
              c.entityType == 'tag' &&
              c.entityId == tag.id &&
              c.operation == 'delete',
        ),
        isTrue,
      );
    });
    test(
      'tag filter matches both tag id and tag name (case/ё-insensitive)',
      () async {
        final t = await openTestRepo(name: 'tags_filter');
        addTearDown(t.dispose);
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Tagged', tags: ['Срочно']),
        );
        final tag = (await t.repo.allTags()).single;
        final byId = await t.repo.filterViews([
          await t.repo.loadView(doc.id) as DocumentView,
        ], DocumentFilter(tagId: tag.id));
        final byName = await t.repo.filterViews([
          byId.single,
        ], DocumentFilter(tagId: 'срочно'));
        expect(byId.map((v) => v.id), [doc.id]);
        expect(byName.map((v) => v.id), [doc.id]);
        final byYo = await t.repo.filterViews([
          byId.single,
        ], const DocumentFilter(tagId: 'СРОЧНО'));
        expect(byYo.map((v) => v.id), [doc.id]);
      },
    );

    test('new tag ids are deterministic across devices', () async {
      final a = await openTestRepo(name: 'tags_det_a', deviceId: 'device-a');
      final b = await openTestRepo(name: 'tags_det_b', deviceId: 'device-b');
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await a.repo.createDocument(
        const DocumentDraft(title: 'A', tags: ['Договор']),
      );
      await b.repo.createDocument(
        const DocumentDraft(title: 'B', tags: ['  договор  ']),
      );
      expect(
        (await a.repo.allTags()).single.id,
        (await b.repo.allTags()).single.id,
      );
    });

    test('rename into a tombstoned tag name resurrects and merges', () async {
      final t = await openTestRepo(name: 'tags_tomb');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Doc', tags: ['old', 'removed']),
      );
      final tags = await t.repo.allTags();
      final old = tags.firstWhere((e) => e.name == 'old');
      final removed = tags.firstWhere((e) => e.name == 'removed');
      await t.repo.deleteTag(removed.id);
      final merged = await t.repo.renameTag(old.id, 'removed');
      expect(merged.name, 'removed');
      final view = await t.repo.loadView(doc.id);
      expect(view!.tags.map((e) => e.name), ['removed']);
      expect((await t.repo.allTags()).map((e) => e.name), ['removed']);
    });
  });

  group('reminder snoozes', () {
    test('snoozes persist, update and clear via saved presets', () async {
      final t = await openTestRepo(name: 'snooze_repo');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Deadline doc'),
      );
      final first = DateTime(2026, 12, 23, 9);
      await t.repo.snoozeReminder(doc.id, first);
      expect(await t.repo.reminderSnoozes(), {
        doc.id: first.millisecondsSinceEpoch,
      });
      final second = DateTime(2026, 12, 25, 9);
      await t.repo.snoozeReminder(doc.id, second);
      expect(await t.repo.reminderSnoozes(), {
        doc.id: second.millisecondsSinceEpoch,
      });
      expect(
        await t.repo.savedPresets(VaultRepository.reminderSnoozePresetType),
        hasLength(1),
      );
      await t.repo.clearReminderSnooze(doc.id);
      expect(await t.repo.reminderSnoozes(), isEmpty);
    });

    test('notification plan excludes snoozed docs until expiry', () async {
      final t = await openTestRepo(name: 'snooze_plan');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        DocumentDraft(title: 'Soon due', dueDate: DateTime(2026, 12, 23)),
      );
      final view = (await t.repo.loadView(doc.id))!;
      final now = DateTime(2026, 12, 22, 8);
      bool hasDoc(NotificationPlan plan) =>
          plan.items.any((i) => i.payload == 'docradar://doc/${doc.id}');

      final before = NotificationService.buildPlan([view], now: now);
      expect(hasDoc(before), isTrue);
      expect(before.overdue + before.critical + before.warning, greaterThan(0));

      final snoozed = NotificationService.buildPlan(
        [view],
        now: now,
        snoozedUntil: {
          doc.id: now.add(const Duration(hours: 2)).millisecondsSinceEpoch,
        },
      );
      expect(hasDoc(snoozed), isFalse);
      expect(snoozed.warning, 0);

      final after = NotificationService.buildPlan(
        [view],
        now: now,
        snoozedUntil: {
          doc.id: now
              .subtract(const Duration(minutes: 1))
              .millisecondsSinceEpoch,
        },
      );
      expect(hasDoc(after), isTrue);
    });

    test(
      'private notification mode hides document titles and numbers',
      () async {
        final t = await openTestRepo(name: 'notify_privacy');
        addTearDown(t.dispose);
        final doc = await t.repo.createDocument(
          DocumentDraft(
            title: 'Совершенно секретный договор',
            docNumber: 'СЕК-42',
            dueDate: DateTime(2026, 12, 23),
          ),
        );
        final view = (await t.repo.loadView(doc.id))!;
        final plan = NotificationService.buildPlan(
          [view],
          now: DateTime(2026, 12, 22, 8),
          hideNotificationTitles: true,
        );
        final items = plan.items.where(
          (i) => i.payload == 'docradar://doc/${doc.id}',
        );
        expect(items, isNotEmpty);
        for (final item in items) {
          expect(item.title, isNot(contains('Совершенно секретный')));
          expect(item.body, isNot(contains('Совершенно секретный')));
          expect(item.title, isNot(contains('СЕК-42')));
          expect(item.body, isNot(contains('СЕК-42')));
        }
        expect(
          plan.items.any((i) => i.title.contains('Документ без названия')),
          isTrue,
        );
      },
    );
  });

  group('controller tags and snoozes', () {
    const password = 'Correct-Horse-9';
    Future<AppController> unlocked(Directory root) async {
      final c = newTestController(root);
      await c.init();
      await c.createVault(password);
      c.acknowledgeRecoveryKey();
      return c;
    }

    Future<void> dispose(AppController c, Directory root) async {
      try {
        if (c.isUnlocked) await c.lock();
      } catch (_) {}
      c.dispose();
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    }

    test(
      'manageable tags hide tags that exist only in locked private workspaces',
      () async {
        final root = Directory.systemTemp.createTempSync('docradar_ctrl_tags_');
        final c = await unlocked(root);
        addTearDown(() => dispose(c, root));

        await c.repo.createDocument(
          const DocumentDraft(title: 'Public', tags: ['public-tag']),
        );
        final ws = await c.repo.createWorkspace('Private');
        await c.repo.createDocument(
          DocumentDraft(
            workspaceId: ws.id,
            title: 'Secret',
            tags: ['hidden-tag'],
          ),
        );
        await c.setWorkspacePrivacy(ws, isPrivate: true, pin: '1234');
        final names = c.manageableTags.map((t) => t.name).toList();
        expect(names, contains('public-tag'));
        expect(names, isNot(contains('hidden-tag')));
        expect(c.visibleTagUsage.values, contains(1));
      },
    );

    test('controller snooze persists and updates notification plan', () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_snooze_');
      final c = await unlocked(root);
      addTearDown(() => dispose(c, root));

      final doc = await c.repo.createDocument(
        DocumentDraft(
          title: 'Snoozed',
          dueDate: DateTime.now().add(const Duration(days: 1)),
        ),
      );
      await c.refreshNotifications();
      expect(c.notificationPlan, isNotNull);
      final until = DateTime.now().add(const Duration(days: 2));
      await c.snoozeReminder(doc.id, until);
      expect(c.reminderSnoozes[doc.id], until.millisecondsSinceEpoch);
      expect(
        c.notificationPlan!.items.any(
          (i) => i.payload == 'docradar://doc/${doc.id}',
        ),
        isFalse,
      );
      await c.clearReminderSnooze(doc.id);
      expect(c.reminderSnoozes.containsKey(doc.id), isFalse);
    });

    test('refresh reschedules notifications after deadline changes', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_ctrl_debounce_',
      );
      final c = await unlocked(root);
      addTearDown(() => dispose(c, root));
      final doc = await c.repo.createDocument(
        DocumentDraft(
          title: 'Tomorrow due',
          dueDate: DateTime.now().add(const Duration(days: 1)),
        ),
      );
      await c.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(
        c.notificationPlan!.items.any(
          (i) => i.payload == 'docradar://doc/${doc.id}',
        ),
        isTrue,
      );
      await c.repo.markDone(doc.id);
      await c.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(
        c.notificationPlan!.items.any(
          (i) => i.payload == 'docradar://doc/${doc.id}',
        ),
        isFalse,
      );
    });

    test(
      'refresh cleans blobs of tombstoned attachments but keeps shared blobs',
      () async {
        final root = Directory.systemTemp.createTempSync('docradar_ctrl_blob_');
        final c = await unlocked(root);
        addTearDown(() => dispose(c, root));
        final d1 = await c.repo.createDocument(
          const DocumentDraft(title: 'One'),
        );
        final d2 = await c.repo.createDocument(
          const DocumentDraft(title: 'Two'),
        );
        final a1 = await c.repo.addAttachmentBytes(
          d1.id,
          Uint8List.fromList([1, 2, 3, 4, 5]),
          filename: 'one.bin',
        );
        final att = a1.attachment!;
        final file = c.repo.blobs.blobFile(att.blobUuid);
        expect(file.existsSync(), isTrue);

        // A second live attachment shares the same encrypted blob.
        await c.repo.addExistingAttachmentToDocument(d2.id, att.id);
        // Simulate a remote tombstone on the first attachment without deleting
        // the shared blob locally.
        await c.repo.db.customStatement(
          'UPDATE attachments SET is_deleted = 1 WHERE id = ?',
          [att.id],
        );
        await c.refresh();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(
          file.existsSync(),
          isTrue,
          reason: 'shared live blob must survive',
        );

        // Deleting the last live reference makes the blob collectable.
        await c.repo.db.customStatement(
          'UPDATE attachments SET is_deleted = 1 WHERE document_id = ?',
          [d2.id],
        );
        await c.refresh();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(file.existsSync(), isFalse);
      },
    );
  });
}
