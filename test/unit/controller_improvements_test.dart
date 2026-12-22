import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/core/ocr/ocr_field_parser.dart';
import 'package:docradar/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_harness.dart';

const _password = 'Correct-Horse-9';

Future<AppController> _unlocked(Directory root) async {
  final c = newTestController(root);
  await c.init();
  expect(c.stage, VaultStage.onboarding);
  expect(await c.createVault(_password), isNotNull);
  c.acknowledgeRecoveryKey();
  expect(c.stage, VaultStage.unlocked);
  return c;
}

Future<void> _dispose(AppController c, Directory root) async {
  try {
    if (c.isUnlocked) await c.lock();
  } catch (_) {}
  try {
    await c.stopSyncServer();
  } catch (_) {}
  c.dispose();
  try {
    root.deleteSync(recursive: true);
  } catch (_) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'controller exposes pinned documents ordered by nearest deadline',
    () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_pins_');
      final c = await _unlocked(root);
      addTearDown(() => _dispose(c, root));

      final later = await c.repo.createDocument(
        DocumentDraft(title: 'Later', dueDate: DateTime(2027, 3, 1)),
      );
      final sooner = await c.repo.createDocument(
        DocumentDraft(title: 'Sooner', dueDate: DateTime(2027, 1, 1)),
      );
      final noDue = await c.repo.createDocument(
        const DocumentDraft(title: 'No deadline'),
      );
      await c.refresh();
      expect(c.pinnedViews, isEmpty);

      await c.togglePinnedDocument(later.id);
      await c.togglePinnedDocument(sooner.id);
      await c.togglePinnedDocument(noDue.id);
      expect(c.isDocumentPinned(sooner.id), isTrue);
      expect(c.pinnedViews.map((v) => v.id), [sooner.id, later.id, noDue.id]);

      await c.togglePinnedDocument(sooner.id);
      expect(c.pinnedViews.map((v) => v.id), [later.id, noDue.id]);
    },
  );

  test(
    'OCR suggestions apply custom fields even when standard fields are filled',
    () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_ocr_');
      final c = await _unlocked(root);
      addTearDown(() => _dispose(c, root));

      final doc = await c.repo.createDocument(
        const DocumentDraft(
          title: 'Passport scan',
          docNumber: '123',
          ownerName: 'Ivanov',
          category: 'Personal',
          isInbox: true,
        ),
      );
      await c.applyOcrSuggestions(
        doc.id,
        const OcrSuggestions(
          inn: '7701234567',
          vin: 'XTA1234567890',
          passportSeriesNumber: '4510 123456',
        ),
      );
      final saved = await c.repo.loadView(doc.id);
      expect(saved, isNotNull);
      final fields =
          jsonDecode(saved!.doc.customFieldsJson) as Map<String, dynamic>;
      expect(fields['inn'], '7701234567');
      expect(fields['vin'], 'XTA1234567890');
      expect(fields['passport'], '4510 123456');
      final audit = await c.repo.auditFor(doc.id);
      expect(audit.any((e) => e.eventType == 'ocr_applied'), isTrue);
    },
  );

  test('OCR suggestions persist workdays deadline mode changes', () async {
    final root = Directory.systemTemp.createTempSync('docradar_ctrl_ocr_wd_');
    final c = await _unlocked(root);
    addTearDown(() => _dispose(c, root));

    final doc = await c.repo.createDocument(
      const DocumentDraft(
        title: 'Order',
        docNumber: '7',
        ownerName: 'Petrov',
        category: 'Orders',
      ),
    );
    await c.applyOcrSuggestions(
      doc.id,
      const OcrSuggestions(deadlineMode: 'workdays', workdaysCount: 10),
    );
    final saved = await c.repo.loadView(doc.id);
    expect(saved!.doc.deadlineMode, 'workdays');
    expect(saved.doc.workdaysCount, 10);
  });

  test(
    'notification plan receives the production calendar from controller',
    () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_notify_');
      final c = await _unlocked(root);
      addTearDown(() => _dispose(c, root));
      expect(c.calendar.hasYear(2026), isTrue);
      await c.refreshNotifications();
      expect(c.notificationPlan, isNotNull);
    },
  );

  test(
    'refresh populates trashedViews and hides deleted docs from active views',
    () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_trash_');
      final c = await _unlocked(root);
      addTearDown(() => _dispose(c, root));

      final doc = await c.repo.createDocument(
        const DocumentDraft(title: 'To trash'),
      );
      await c.repo.softDeleteDocument(doc.id);
      await c.refresh();
      expect(c.trashedViews.map((v) => v.id), contains(doc.id));
      expect(c.visibleViews.map((v) => v.id), isNot(contains(doc.id)));
      expect(c.viewById(doc.id), isNull);

      await c.repo.restoreDocument(doc.id);
      await c.refresh();
      expect(c.trashedViews.map((v) => v.id), isNot(contains(doc.id)));
      expect(c.visibleViews.map((v) => v.id), contains(doc.id));
      expect(c.viewById(doc.id), isNotNull);
    },
  );

  test(
    'pending OCR and visible attachments exclude locked private workspaces',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_ctrl_ocr_priv_',
      );
      final c = await _unlocked(root);
      addTearDown(() => _dispose(c, root));

      final ws = await c.repo.createWorkspace('Private scans');
      final doc = await c.repo.createDocument(
        DocumentDraft(workspaceId: ws.id, title: 'Secret scan'),
      );
      final added = await c.repo.addAttachmentBytes(
        doc.id,
        Uint8List.fromList([1, 2, 3, 4]),
        filename: 'secret-scan.txt',
        mimeType: 'text/plain',
      );
      final attId = added.attachment!.id;
      await c.refresh();
      expect(c.pendingOcrAttachments.map((a) => a.id), contains(attId));

      await c.setWorkspacePrivacy(ws, isPrivate: true, pin: '1234');
      expect(c.pendingOcrAttachments, isEmpty);
      expect(c.visibleAttachments, isEmpty);
      expect(await c.runOcrForAttachment(attId), isNull);

      expect(await c.unlockPrivateWorkspace(ws.id, pin: '1234'), isNull);
      await c.refresh();
      expect(c.pendingOcrAttachments.map((a) => a.id), contains(attId));
    },
  );
}
