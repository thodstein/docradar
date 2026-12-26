import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/web_vault_backend.dart';
import 'package:docradar/core/crypto/blob_store.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/crypto/drb1.dart';
import 'package:docradar/core/database/app_database.dart' show PairedDevicesCompanion;
import 'package:docradar/core/documents/cover_letter_generator.dart';
import 'package:docradar/core/documents/ocr_diff.dart';
import 'package:docradar/core/import/eml_parser.dart';
import 'package:docradar/core/security/telegram_notifier.dart';
import 'package:docradar/core/webauth/web_crypto.dart';
import 'package:docradar/core/web_server/web_api_backend.dart';
import 'package:docradar/core/web_server/web_auth_middleware.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/domain/routing_decision.dart';
import 'package:docradar/services/export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../support/widget_harness.dart';

Uint8List _png() {
  final im = img.Image(width: 60, height: 80);
  img.fill(im, color: img.ColorRgb8(240, 240, 240));
  return Uint8List.fromList(img.encodePng(im));
}

class _RecordingTelegramNotifier extends TelegramNotifier {
  int digestCalls = 0;
  int listCalls = 0;
  int testCalls = 0;
  List<TelegramAlertItem> lastItems = const [];

  @override
  Future<bool> sendDigest({
    required bool enabled,
    String? token,
    String? chatId,
    required Iterable<TelegramAlertItem> items,
    DateTime? now,
  }) async {
    digestCalls++;
    lastItems = items.toList();
    return enabled && (token ?? '').isNotEmpty && (chatId ?? '').isNotEmpty;
  }

  @override
  Future<bool> sendList({
    required bool enabled,
    String? token,
    String? chatId,
    required Iterable<TelegramAlertItem> items,
    DateTime? now,
  }) async {
    listCalls++;
    lastItems = items.toList();
    return enabled && (token ?? '').isNotEmpty && (chatId ?? '').isNotEmpty;
  }

  @override
  Future<bool> sendTest({
    required bool enabled,
    String? token,
    String? chatId,
  }) async {
    testCalls++;
    return enabled && (token ?? '').isNotEmpty && (chatId ?? '').isNotEmpty;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_enh_int_');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<AppController> unlocked({TelegramNotifier? notifier}) async {
    final c = AppController(
      rootDirOverride: root,
      secureStore: MemoryKeyStore(),
      kdfParams: KdfParams.fast,
      useLocalAuth: false,
      telegramNotifier: notifier,
    );
    await c.init();
    await c.createVault('Correct-Horse-9');
    c.acknowledgeRecoveryKey();
    return c;
  }

  group('E2 Trash retention and signatures', () {
    test('TrashPolicy supports 30 / 90 / never', () {
      final today = DateTime(2026, 12, 24);
      final old = DateTime(2026, 10, 1).millisecondsSinceEpoch;
      expect(TrashPolicy.isExpired(old, today, retentionDays: 30), isTrue);
      expect(TrashPolicy.isExpired(old, today, retentionDays: 90), isFalse);
      expect(TrashPolicy.isExpired(old, today, retentionDays: 0), isFalse);
      expect(TrashPolicy.labelFor(30), '30 дней');
      expect(TrashPolicy.labelFor(0), 'Никогда');
    });

    test('purgeExpiredTrash honours configurable retention', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final oldDoc = await c.repo.createDocument(
        const DocumentDraft(title: 'Старый'),
      );
      final freshDoc = await c.repo.createDocument(
        const DocumentDraft(title: 'Свежий'),
      );
      await c.repo.softDeleteDocument(oldDoc.id);
      await c.repo.softDeleteDocument(freshDoc.id);
      final oldTs = DateTime.now()
          .subtract(const Duration(days: 45))
          .millisecondsSinceEpoch;
      await c.repo.db.customStatement(
        'UPDATE documents SET deleted_at = ? WHERE id = ?',
        [oldTs, oldDoc.id],
      );
      final purged = await c.repo.purgeExpiredTrash(olderThanDays: 30);
      expect(purged, 1);
      expect(await c.repo.loadView(oldDoc.id), isNull);
      expect(await c.repo.loadView(freshDoc.id), isNotNull);
    });

    test(
      'drag-and-drop parent + .sig links signature and ZIP includes it',
      () async {
        final c = await unlocked();
        addTearDown(() async {
          try {
            await c.lock();
          } catch (_) {}
          c.dispose();
        });
        final parent = File(p.join(root.path, 'scan.png'))
          ..writeAsBytesSync(_png());
        final sig = File(p.join(root.path, 'scan.png.sig'))
          ..writeAsBytesSync(utf8.encode('FAKE-SIGNATURE-BYTES'));
        final results = await c.importFiles([sig, parent], toInbox: true);
        expect(results.length, 2);
        expect(results.every((r) => r.status == 'imported'), isTrue);
        final docId = results
            .firstWhere((r) => r.filename == 'scan.png')
            .documentId!;
        final view = (await c.repo.loadView(docId))!;
        expect(view.attachments.length, 2);
        final primary = view.attachments.firstWhere((a) => a.role == 'primary');
        final signature = view.attachments.firstWhere(
          (a) => a.role == 'signature',
        );
        expect(signature.parentAttachmentId, primary.id);
        expect(ExportService.isSignatureAttachment(signature), isTrue);
        expect(ExportService.roleLabel('signature'), 'ЭЦП');

        final zip = await c.buildBundleZip([view]);
        final archive = ZipDecoder().decodeBytes(zip);
        final names = archive.files.map((f) => f.name).toList();
        expect(names.any((n) => n.endsWith('.sig')), isTrue);
      },
    );

    test(
      'same signature bytes may be attached to different documents',
      () async {
        final c = await unlocked();
        addTearDown(() async {
          try {
            await c.lock();
          } catch (_) {}
          c.dispose();
        });
        final docA = await c.repo.createDocument(
          const DocumentDraft(title: 'Документ A'),
        );
        final docB = await c.repo.createDocument(
          const DocumentDraft(title: 'Документ B'),
        );
        final sigBytes = Uint8List.fromList(utf8.encode('SHARED-SIGNATURE'));
        final a = await c.repo.addAttachmentBytes(
          docA.id,
          sigBytes,
          filename: 'a.pdf.sig',
          mimeType: 'application/pkcs7-signature',
          role: 'signature',
        );
        final b = await c.repo.addAttachmentBytes(
          docB.id,
          sigBytes,
          filename: 'b.pdf.sig',
          mimeType: 'application/pkcs7-signature',
          role: 'signature',
        );
        expect(a.duplicateAttachment, isNull);
        expect(b.duplicateAttachment, isNull);
        expect(a.attachment, isNotNull);
        expect(b.attachment, isNotNull);
      },
    );

    test('addAttachmentsToDocument links .p7s to existing parent', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final doc = await c.repo.createDocument(
        const DocumentDraft(title: 'Договор'),
      );
      final parent = File(p.join(root.path, 'dogovor.pdf'))
        ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));
      final sig = File(p.join(root.path, 'dogovor.pdf.p7s'))
        ..writeAsBytesSync(utf8.encode('P7S-BYTES'));
      final res = await c.addAttachmentsToDocument(doc.id, [sig, parent]);
      expect(res.every((r) => r.status == 'imported'), isTrue);
      final view = (await c.repo.loadView(doc.id))!;
      final primary = view.attachments.firstWhere((a) => a.role == 'primary');
      final signature = view.attachments.firstWhere(
        (a) => a.role == 'signature',
      );
      expect(signature.parentAttachmentId, primary.id);
    });
  });

  group('E3 .eml import, requisites and cover letter', () {
    test('.eml creates correspondence card with attachments and signature', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final pngB64 = base64Encode(_png());
      final sigB64 = base64Encode(utf8.encode('SIG-DATA'));
      final raw =
          'From: =?UTF-8?B?${base64Encode(utf8.encode('МЧС России'))}?= <mchs@example.ru>\r\n'
          'To: user@example.ru\r\n'
          'Subject: =?UTF-8?B?${base64Encode(utf8.encode('Предписание № 45/2026'))}?=\r\n'
          'Date: Tue, 12 Mar 2026 10:30:00 +0300\r\n'
          'MIME-Version: 1.0\r\n'
          'Content-Type: multipart/mixed; boundary="b1"\r\n'
          '\r\n'
          '--b1\r\n'
          'Content-Type: text/plain; charset=UTF-8\r\n'
          'Content-Transfer-Encoding: 8bit\r\n'
          '\r\n'
          'Прошу устранить нарушения в срок.\r\n'
          '--b1\r\n'
          'Content-Type: image/png; name="scan.png"\r\n'
          'Content-Disposition: attachment; filename="scan.png"\r\n'
          'Content-Transfer-Encoding: base64\r\n'
          '\r\n'
          '$pngB64\r\n'
          '--b1\r\n'
          'Content-Type: application/pkcs7-signature; name="scan.png.sig"\r\n'
          'Content-Disposition: attachment; filename="scan.png.sig"\r\n'
          'Content-Transfer-Encoding: base64\r\n'
          '\r\n'
          '$sigB64\r\n'
          '--b1--\r\n';
      final eml = File(p.join(root.path, 'letter.eml'))
        ..writeAsBytesSync(utf8.encode(raw));
      final results = await c.importFiles([eml], toInbox: true);
      expect(results.single.status, 'imported');
      final docId = results.single.documentId!;
      final view = (await c.repo.loadView(docId))!;
      expect(view.doc.docType, 'correspondence');
      expect(view.title, 'Предписание № 45/2026');
      expect(view.doc.issuer, contains('МЧС России'));
      expect(view.issueDate, isNotNull);
      expect(view.issueDate!.year, 2026);
      expect(view.issueDate!.month, 3);
      expect(view.issueDate!.day, 12);
      expect(view.doc.notes, contains('Прошу устранить нарушения'));
      expect(view.attachments.length, 2);
      final primary = view.attachments.firstWhere((a) => a.role == 'primary');
      final signature = view.attachments.firstWhere(
        (a) => a.role == 'signature',
      );
      expect(signature.parentAttachmentId, primary.id);
    });

    test('HTML-only .eml falls back to readable text notes', () {
      final msg = EmlParser.parseString(
        'From: sender@example.ru\r\n'
        'Subject: HTML письмо\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: text/html; charset=UTF-8\r\n'
        '\r\n'
        '<html><head><style>p{color:red}</style></head><body>'
        '<p>Прошу&nbsp;рассмотреть</p><div>Заявление &amp; приложения</div>'
        '</body></html>',
      );
      final fields = EmlParser.toDocumentFields(msg);
      expect(fields['title'], 'HTML письмо');
      expect(fields['notes'], contains('Прошу рассмотреть'));
      expect(fields['notes'], contains('Заявление & приложения'));
      expect(fields['notes'], isNot(contains('color:red')));
    });

    test(
      'requisites formatter and cover letter context use card data',
      () async {
        final c = await unlocked();
        addTearDown(() async {
          try {
            await c.lock();
          } catch (_) {}
          c.dispose();
        });
        final doc = await c.repo.createDocument(
          DocumentDraft(
            docType: 'prescription',
            title: 'Предписание',
            docNumber: '45/2026',
            issuer: 'МЧС России',
            issueDate: DateTime(2026, 3, 12),
            dueDate: DateTime(2026, 6, 12),
          ),
        );
        await c.repo.addActionItem(
          doc.id,
          description: 'Устранить нарушение',
          dueDate: DateTime(2026, 6, 1),
        );
        final items = (await c.repo.loadView(doc.id))!.actionItems;
        await c.repo.setActionItemStatus(items.first.id, 'done');
        final view = (await c.repo.loadView(doc.id))!;
        final line = c.requisitesFor(view);
        expect(line, contains('Предписание'));
        expect(line, contains('№ 45/2026'));
        expect(line, contains('от 12.03.2026'));
        expect(line, contains('выд. МЧС России'));
        expect(line, contains('срок до 12.06.2026'));
        final ctx = c.coverLetterContextFor(view, addressee: 'Руководителю');
        expect(ctx.executedItems, contains('Устранить нарушение'));
        final text = CoverLetterGenerator.render(
          CoverLetterGenerator.defaultTemplate,
          ctx,
        );
        expect(text, contains('45/2026'));
        expect(text, contains('МЧС России'));
        expect(text, contains('Устранить нарушение'));
        expect(text, isNot(contains('{')));
      },
    );
  });

  group('E4 Inspection, OCR diff and financial calendar', () {
    test('inspection mode restricts documents and folder subtree', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final folder = await c.archiveRepo.createFolder(name: 'Проверка');
      final child = await c.archiveRepo.createFolder(
        name: 'Дочерняя',
        parentId: folder.id,
      );
      final inFolder = await c.repo.createDocument(
        DocumentDraft(title: 'В папке', folderId: child.id),
      );
      final other = await c.repo.createDocument(
        const DocumentDraft(title: 'Другой'),
      );
      await c.refresh();
      c.enterInspectionForFolder(folder.id);
      expect(c.inspectionMode, isTrue);
      expect(c.canViewDocument(inFolder.id), isTrue);
      expect(c.canViewDocument(other.id), isFalse);
      expect(c.inspectionViews.map((v) => v.id), [inFolder.id]);
      c.exitInspectionMode();
      expect(c.inspectionMode, isFalse);
      expect(c.canViewDocument(other.id), isTrue);
    });

    test('OCR diff texts combine attachment OCR of both versions', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final oldDoc = await c.repo.createDocument(
        const DocumentDraft(title: 'Договор v1'),
      );
      final oldAtt = await c.repo.addAttachmentBytes(
        oldDoc.id,
        _png(),
        filename: 'v1.png',
        mimeType: 'image/png',
      );
      await c.repo.updateAttachmentOcr(
        oldAtt.attachment!.id,
        ocrText: 'Старый текст договора',
        status: 'done',
      );
      final newDoc = await c.repo.createNewVersion(oldDoc.id);
      final im2 = img.Image(width: 61, height: 80);
      img.fill(im2, color: img.ColorRgb8(230, 230, 230));
      final newAtt = await c.repo.addAttachmentBytes(
        newDoc.id,
        Uint8List.fromList(img.encodePng(im2)),
        filename: 'v2.png',
        mimeType: 'image/png',
      );
      await c.repo.updateAttachmentOcr(
        newAtt.attachment!.id,
        ocrText: 'Новый текст договора',
        status: 'done',
      );
      final texts = await c.versionOcrTexts(newDoc.id);
      expect(texts, isNotNull);
      expect(texts!.oldText, contains('Старый текст'));
      expect(texts.newText, contains('Новый текст'));
      final segments = OcrDiff.diff(texts.oldText, texts.newText);
      expect(segments.any((s) => s.kind == OcrDiffKind.removed), isTrue);
      expect(segments.any((s) => s.kind == OcrDiffKind.added), isTrue);
    });

    test('financial calendar windows and registry cost filter', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final today = c.repo.today;
      final soon = await c.repo.createDocument(
        DocumentDraft(
          title: 'Скоро',
          dueDate: today.add(const Duration(days: 10)),
          estimatedCost: 1000,
          currency: 'RUB',
        ),
      );
      final later = await c.repo.createDocument(
        DocumentDraft(
          title: 'Позже',
          dueDate: today.add(const Duration(days: 200)),
          estimatedCost: 50,
          currency: 'USD',
        ),
      );
      await c.refresh();
      final windows = c.financialWindows;
      expect(windows.length, 3);
      final w30 = windows.firstWhere((w) => w.days == 30);
      expect(w30.items.map((i) => i.documentId), contains(soon.id));
      expect(w30.items.map((i) => i.documentId), isNot(contains(later.id)));
      expect(w30.totals.single.currency, 'RUB');
      expect(w30.totals.single.amount, 1000);
      final w365 = windows.firstWhere((w) => w.days == 365);
      expect(w365.items.map((i) => i.documentId), contains(later.id));
      expect(w365.totals.map((t) => t.currency), containsAll(['RUB', 'USD']));
      final filtered = await c.repo.filterViews(
        c.visibleViews,
        const DocumentFilter(costWindowDays: 30),
      );
      expect(filtered.map((v) => v.id), contains(soon.id));
      expect(filtered.map((v) => v.id), isNot(contains(later.id)));
    });
  });

  group('E5 Telegram and WoL controller integration', () {
    test(
      'Telegram token stored in secure store; disabled sends nothing',
      () async {
        final notifier = _RecordingTelegramNotifier();
        final c = await unlocked(notifier: notifier);
        addTearDown(() async {
          try {
            await c.lock();
          } catch (_) {}
          c.dispose();
        });
        await c.saveTelegramToken('secret-token');
        expect(await c.telegramToken(), 'secret-token');
        expect(await c.sendTelegramTest(), isFalse);
        expect(notifier.testCalls, 1);
        await c.updateSettings((s) {
          s.telegramEnabled = true;
          s.telegramChatId = '12345';
          s.digestHour = 0;
          s.digestMinute = 0;
        });
        expect(await c.sendTelegramTest(), isTrue);
        final doc = await c.repo.createDocument(
          DocumentDraft(
            title: 'Срочный документ',
            docNumber: 'SECRET-NUMBER-77',
            category: 'Проверки',
            dueDate: c.repo.today.add(const Duration(days: 1)),
          ),
        );
        await c.refresh();
        await c.refreshNotifications();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(notifier.digestCalls, greaterThanOrEqualTo(1));
        expect(notifier.lastItems, isNotEmpty);
        expect(notifier.lastItems.first.category, 'Проверки');
        expect(notifier.lastItems.first.daysLeft, isNotNull);
        expect(doc.id, isNotEmpty);
        // Payload whitelist never carries document numbers or OCR text.
        final payload = TelegramNotifier.buildDigestItems(notifier.lastItems);
        expect(payload.first.keys.toSet(), {'title', 'category', 'daysLeft'});
      },
    );

    test('wakePc reports unknown MAC when no paired device has one', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final err = await c.wakePc();
      expect(err, contains('MAC-адрес ПК неизвестен'));
    });
  });

  group('W2 WebVaultBackend privacy and upload validation', () {
    test('locked private workspaces are excluded from web API', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final privateWs = await c.repo.createWorkspace('Личное', isPrivate: true);
      final publicDoc = await c.repo.createDocument(
        const DocumentDraft(title: 'Публичный'),
      );
      final privateDoc = await c.repo.createDocument(
        DocumentDraft(title: 'Секретный', workspaceId: privateWs.id),
      );
      final pubPng = _png();
      final pubAtt = await c.repo.addAttachmentBytes(
        publicDoc.id,
        pubPng,
        filename: 'public.png',
        mimeType: 'image/png',
      );
      final privAtt = await c.repo.addAttachmentBytes(
        privateDoc.id,
        Uint8List.fromList(img.encodePng(img.Image(width: 62, height: 80))),
        filename: 'private.png',
        mimeType: 'image/png',
      );
      await c.refresh();
      final backend = WebVaultBackend(
        repo: c.repo,
        vault: c.vault,
        deviceName: 'PC',
        schemaVersion: 5,
        isVisible: c.isViewAccessible,
        isWorkspaceAccessible: c.isWorkspaceAccessible,
      );
      final boot = await backend.bootstrap();
      final ids = [
        for (final d in (boot['documents'] as List))
          (d as Map)['id'].toString(),
      ];
      expect(ids, contains(publicDoc.id));
      expect(ids, isNot(contains(privateDoc.id)));
      expect(await backend.documentDetail(privateDoc.id), isNull);
      expect(await backend.documentDetail(publicDoc.id), isNotNull);
      expect(await backend.search('Секретный'), isEmpty);
      expect(await backend.encryptedBlob(privAtt.attachment!.blobUuid), isNull);
      expect(
        await backend.encryptedBlob(pubAtt.attachment!.blobUuid),
        isNotNull,
      );
      expect(
        await backend.exportBundle(documentIds: [privateDoc.id], format: 'zip'),
        isNull,
      );
      // Invalid upload (wrong hash / nonce) is rejected before storing.
      final badBlob = await Drb1ChunkCipher.encrypt(
        Uint8List.fromList([1, 2, 3]),
        c.vault.dek,
        'upload-uuid-1',
      );
      await expectLater(
        backend.importEncrypted(
          WebUploadRequest(
            blobUuid: 'upload-uuid-1',
            filename: 'bad.png',
            mimeType: 'image/png',
            encryptedBlob: badBlob.bytes,
            nonceB64: base64Encode(badBlob.baseNonce),
            sha256: 'f' * 64,
            sizeBytes: badBlob.bytes.length,
            plainBytes: 3,
          ),
        ),
        throwsA(isA<FormatException>()),
      );

      // Upload into a folder of another accessible workspace keeps that
      // workspace (never silently puts the card into the default workspace).
      final otherWs = await c.repo.createWorkspace('Работа');
      final otherFolder = await c.archiveRepo.createFolder(
        workspaceId: otherWs.id,
        name: 'Договоры',
      );
      final plain = Uint8List.fromList(utf8.encode('valid-web-upload'));
      const uploadUuid = 'upload-uuid-valid-1';
      final good = await Drb1ChunkCipher.encrypt(
        plain,
        c.vault.dek,
        uploadUuid,
      );
      final uploaded = await backend.importEncrypted(
        WebUploadRequest(
          blobUuid: uploadUuid,
          filename: 'scan.pdf',
          mimeType: 'application/pdf',
          encryptedBlob: good.bytes,
          nonceB64: base64Encode(good.baseNonce),
          sha256: WebCrypto.sha256Hex(plain),
          sizeBytes: good.bytes.length,
          plainBytes: plain.length,
          folderId: otherFolder.id,
        ),
      );
      final uploadedView = await c.repo.loadView(
        uploaded['document_id'].toString(),
      );
      expect(uploadedView, isNotNull);
      expect(uploadedView!.doc.workspaceId, otherWs.id);
      expect(uploadedView.doc.folderId, otherFolder.id);
      expect(uploadedView.isArchived, isTrue);
    });
  });

  group('Audit fixes regressions', () {
    test('BlobStore rejects traversal and invalid blob identifiers', () {
      final dir = Directory.systemTemp.createTempSync('docradar_blob_guard_');
      addTearDown(() {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = BlobStore(blobsDir: dir, tempDir: dir);
      expect(store.isValidBlobId('valid-uuid_123'), isTrue);
      expect(store.isValidBlobId('../escape'), isFalse);
      expect(store.isValidBlobId('a/b'), isFalse);
      expect(store.isValidBlobId(''), isFalse);
      expect(() => store.blobFile('../escape'), throwsFormatException);
      expect(store.exists('../escape'), isFalse);
    });

    test('Legal Hold blocks manual OCR edits and reprocessing', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final doc = await c.repo.createDocument(
        const DocumentDraft(title: 'Несгораемый'),
      );
      final added = await c.repo.addAttachmentBytes(
        doc.id,
        _png(),
        filename: 'scan.png',
        mimeType: 'image/png',
      );
      await c.refresh();
      expect(await c.setDocumentLegalHold(doc.id, true), isTrue);
      c.errorMessage = null;
      expect(
        await c.updateOcrTextManually(added.attachment!.id, 'нельзя'),
        isNull,
      );
      expect(c.errorMessage, contains('Legal Hold'));
      c.errorMessage = null;
      expect(await c.runOcrForAttachment(added.attachment!.id), isNull);
      expect(c.errorMessage, contains('Legal Hold'));
    });

    test(
      'Batch Undo survives refresh and clears/restores suggestions',
      () async {
        final c = await unlocked();
        addTearDown(() async {
          try {
            await c.lock();
          } catch (_) {}
          c.dispose();
        });
        final folder = await c.archiveRepo.createFolder(name: 'Договоры');
        final doc = await c.repo.createDocument(
          DocumentDraft(
            title: 'Договор с подсказкой',
            customFields: {
              'routing_suggestion_folder_id': folder.id,
              'routing_suggestion_confidence': 0.6,
              'routing_suggestion_reason': 'тест',
            },
          ),
        );
        await c.refresh();
        final batchId = await c.applyRoutingBatch([
          RoutingDecision(
            documentId: doc.id,
            targetFolderId: folder.id,
            resolvedPath: 'Договоры',
            confidence: 0.6,
            source: 'taxonomy',
            reason: 'тест',
            autoActions: const {
              'tags': ['Тест'],
              'retention_years': 3,
            },
          ),
        ]);
        expect(batchId, isNotNull);
        await c.refresh();
        expect(c.lastRoutingBatchId, batchId);
        final moved = (await c.repo.loadView(doc.id))!;
        expect(moved.doc.folderId, folder.id);
        expect(
          moved.doc.customFieldsJson,
          isNot(contains('routing_suggestion_')),
        );

        await c.undoRoutingBatch(batchId!);
        expect(c.lastRoutingBatchId, isNull);
        final restored = (await c.repo.loadView(doc.id))!;
        expect(restored.doc.folderId, isNull);
        expect(restored.doc.customFieldsJson, contains('routing_suggestion_'));
      },
    );

    test(
      'legacy web PIN migrates out of settings.json into secure store',
      () async {
        final dir = Directory(p.join(root.path, 'DocRadar'))
          ..createSync(recursive: true);
        final settingsFile = File(p.join(dir.path, 'settings.json'));
        settingsFile.writeAsStringSync(
          jsonEncode({'web_access_pin': '654321'}),
        );
        final store = MemoryKeyStore();
        final c = AppController(
          rootDirOverride: root,
          secureStore: store,
          kdfParams: KdfParams.fast,
          useLocalAuth: false,
        );
        addTearDown(c.dispose);
        await c.init();
        expect(c.ensureWebPin(), '654321');
        expect(c.settings.webAccessPin, isEmpty);
        expect(await store.read('docradar.web.pin'), '654321');
        expect(settingsFile.readAsStringSync(), isNot(contains('654321')));
      },
    );

    test('locked private workspace archive metadata stays hidden', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final privateWs = await c.repo.createWorkspace(
        'Секретное',
        isPrivate: true,
      );
      final privateFolder = await c.archiveRepo.createFolder(
        workspaceId: privateWs.id,
        name: 'Секретная папка',
      );
      await c.routingRepo.saveRule(
        workspaceId: privateWs.id,
        name: 'Секретное правило',
        conditions: {
          'op': 'AND',
          'rules': [
            {'field': 'title', 'operator': 'contains', 'value': 'секрет'},
          ],
        },
      );
      await c.refresh();
      expect(
        c.archiveFolders.map((f) => f.id),
        isNot(contains(privateFolder.id)),
      );
      expect(
        c.routingRules.map((r) => r.name),
        isNot(contains('Секретное правило')),
      );
      // Unlocking via PIN refreshes archive metadata; locking hides it again.
      await c.setWorkspacePin(privateWs.id, '2468');
      expect(await c.unlockPrivateWorkspace(privateWs.id, pin: '2468'), isNull);
      expect(c.archiveFolders.map((f) => f.id), contains(privateFolder.id));
      c.lockPrivateWorkspace(privateWs.id);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(
        c.archiveFolders.map((f) => f.id),
        isNot(contains(privateFolder.id)),
      );
    });
  });

  group('E2.3 web sessions controller', () {
    test('lists sessions and revokes all tokens', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final auth = WebAuthService(db: c.repo.db, pinProvider: () => '123456');
      final s = await auth.createSession(
        clientIp: '10.0.0.2',
        userAgent: 'TestBrowser/1.0',
      );
      final list = await c.webSessions();
      expect(list.map((e) => e.id), contains(s.id));
      final revoked = await c.revokeAllWebSessions();
      expect(revoked, 1);
      expect(await auth.authenticate(s.id), isNull);
      expect((await c.webSessions()).first.isRevoked, 1);
    });

    test('updatePairedDeviceNetworking persists normalized MAC and rejects malformed MAC', () async {
      final c = await unlocked();
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      await c.repo.db.into(c.repo.db.pairedDevices).insert(
        PairedDevicesCompanion.insert(
          deviceId: 'pc-mac-test',
          deviceName: 'Home PC',
          platform: 'windows',
          certFingerprintSha256: 'fp-test',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      final dev = (await c.pairedDevices())
          .firstWhere((d) => d.deviceId == 'pc-mac-test');
      await c.updatePairedDeviceNetworking(
        dev,
        deviceRole: 'primary_vault',
        vpnHost: '100.64.0.1',
        vpnPort: 47821,
        macAddress: 'aa-bb-cc-11-22-33',
        fallbackMirrorEnabled: true,
      );
      final updated = (await c.pairedDevices())
          .firstWhere((d) => d.deviceId == 'pc-mac-test');
      expect(updated.macAddress, 'AA:BB:CC:11:22:33');
      expect(
        () => c.updatePairedDeviceNetworking(
          updated,
          deviceRole: 'primary_vault',
          macAddress: 'not-a-mac',
          fallbackMirrorEnabled: true,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
