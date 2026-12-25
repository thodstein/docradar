import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/web_vault_backend.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/starter_pack_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_harness.dart';

const _password = 'Correct-Horse-9';

Future<void> _disposeController(AppController c) async {
  try {
    if (c.isUnlocked) await c.lock();
  } catch (_) {}
  try {
    await c.stopWebAccess(disableSetting: false);
  } catch (_) {}
  try {
    await c.stopSyncServer();
  } catch (_) {}
  c.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StarterPackService & Quick Start', () {
    test('ensureDefaultArchiveStructure seeds 5 presets and 5 smart folders idempotently', () async {
      final root = Directory.systemTemp.createTempSync('docradar_starter_struct_');
      final c = newTestController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await c.init();
      await c.createVault(_password);
      c.acknowledgeRecoveryKey();

      final first = await StarterPackService.ensureDefaultArchiveStructure(
        archive: c.archiveRepo,
        routing: c.routingRepo,
        repo: c.repo,
      );
      expect(first.foldersCreated, greaterThan(0));
      expect(first.smartFoldersCreated, 5);
      expect(first.rulesImported, greaterThanOrEqualTo(5));

      final smartCount = (await c.archiveRepo.smartFolders()).length;
      final folderCount = (await c.archiveRepo.allFolders()).length;
      final ruleCount = (await c.routingRepo.rules()).length;

      final second = await StarterPackService.ensureDefaultArchiveStructure(
        archive: c.archiveRepo,
        routing: c.routingRepo,
        repo: c.repo,
      );
      expect(second.foldersCreated, 0);
      expect(second.smartFoldersCreated, 0);
      expect(second.rulesImported, 0);
      expect((await c.archiveRepo.smartFolders()).length, smartCount);
      expect((await c.archiveRepo.allFolders()).length, folderCount);
      expect((await c.routingRepo.rules()).length, ruleCount);
    });

    test('seedReadyWorkspace populates full demo dataset and never duplicates or deletes user docs', () async {
      final root = Directory.systemTemp.createTempSync('docradar_starter_seed_');
      final c = newTestController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await c.init();
      await c.createVault(_password);
      c.acknowledgeRecoveryKey();

      final userDoc = await c.repo.createDocument(
        const DocumentDraft(title: 'Пользовательский документ'),
      );

      final res = await StarterPackService.seedReadyWorkspace(controller: c);
      expect(res.smartFoldersCreated, 5);
      expect(res.documentsCreated, 9); // 8 starter docs (DOC-0005 has v1 + v2)
      expect(res.dossiersCreated, 3);
      expect(res.tagsCreated, greaterThanOrEqualTo(9));

      final views = await c.repo.loadAllViews();
      expect(views.any((v) => v.id == userDoc.id), isTrue);

      // Check paired signatures (.sig and .p7s), Legal Hold, OCR Diff, Inbox, Retention.
      final doc1 = views.firstWhere((v) => v.doc.inventoryCode == 'DOC-0001');
      expect(doc1.attachments.any((a) => a.role == 'signature'), isTrue);
      expect(doc1.actionItems.length, 3);

      final doc5v1 = views.firstWhere((v) => v.doc.inventoryCode == 'DOC-0005-V1');
      final doc5v2 = views.firstWhere((v) => v.doc.inventoryCode == 'DOC-0005');
      expect(doc5v1.doc.isLocked, 1);
      expect(doc5v1.isArchived, isTrue);
      expect(doc5v2.doc.parentVersionId, doc5v1.id);

      final doc6 = views.firstWhere((v) => v.doc.inventoryCode == 'DOC-0006');
      expect(doc6.attachments.any((a) => a.originalFilename.endsWith('.p7s')), isTrue);
      expect(doc6.isArchived, isTrue);

      final doc7 = views.firstWhere((v) => v.doc.inventoryCode == 'DOC-0007');
      expect(doc7.isInbox, isTrue);

      final doc8 = views.firstWhere((v) => v.doc.inventoryCode == 'DOC-0008');
      expect(doc8.isRetentionDue, isTrue);

      // Re-running is strictly idempotent.
      final again = await StarterPackService.seedReadyWorkspace(controller: c);
      expect(again.documentsCreated, 0);
      expect(again.smartFoldersCreated, 0);
      expect(again.dossiersCreated, 0);
      expect((await c.repo.loadAllViews()).length, views.length);
    });

    test('quickStartVault opens dashboard directly, supports passwordless unlock, and clears on password change', () async {
      final root = Directory.systemTemp.createTempSync('docradar_quickstart_');
      final c = newTestController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await c.init();
      expect(c.stage, VaultStage.onboarding);

      final ok = await c.quickStartVault(autoStartWebAccess: false);
      expect(ok, isTrue);
      expect(c.stage, VaultStage.unlocked);
      expect(c.onboardingRecoveryKey, isNull);
      expect(c.hasQuickStartKey, isTrue);
      expect(c.smartFolders.length, 5);
      expect(c.dossiers.length, 3);
      expect(c.visibleViews.length, greaterThanOrEqualTo(9));

      await c.lock();
      expect(c.stage, VaultStage.locked);
      expect(await c.unlockWithQuickStart(), isTrue);
      expect(c.stage, VaultStage.unlocked);

      final backend = WebVaultBackend(
        repo: c.repo,
        vault: c.vault,
        deviceName: c.device.name,
        schemaVersion: 5,
      );
      final bootstrap = await backend.bootstrap();
      expect((bootstrap['smart_folders'] as List).length, 5);
      final costs = (bootstrap['upcoming_costs'] as Map).cast<String, dynamic>();
      expect(costs.keys, containsAll(['days_30', 'days_90', 'days_365']));
      final stats = (bootstrap['stats'] as Map).cast<String, dynamic>();
      expect(
        stats.keys,
        containsAll(['total', 'overdue', 'critical', 'warning', 'in_progress', 'ok', 'done', 'archived', 'inbox']),
      );
      final sampleId = c.visibleViews.firstWhere((v) => v.doc.inventoryCode == 'DOC-0001').id;
      final detail = await backend.documentDetail(sampleId);
      expect((detail?['requisites_line'] as String?)?.isNotEmpty, isTrue);

      final pw = await c.secureStore.read('docradar.quickstart.password');
      expect(pw, isNotNull);
      final err = await c.changeMasterPassword(pw!, 'New-User-Password-42');
      expect(err, isNull);
      expect(c.hasQuickStartKey, isFalse);
      await c.lock();
      expect(await c.unlockWithQuickStart(), isFalse);
      expect(await c.unlock('New-User-Password-42'), isTrue);
    });
  });
}
