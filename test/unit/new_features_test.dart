import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/core/calendar/deadline_calculator.dart';
import 'package:docradar/core/calendar/deadline_calendar.dart';
import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/calendar/workday_calculator.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/pdf/qr_label_builder.dart';
import 'package:docradar/core/utils/app_help.dart';
import 'package:docradar/data/models.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:docradar/features/reports/xlsx_exporter.dart';
import 'package:docradar/services/backup_service.dart';
import 'package:docradar/services/document_scanner_service.dart';
import 'package:docradar/services/font_service.dart';
import 'package:docradar/services/notification_service.dart';
import 'package:docradar/services/ocr_service.dart';
import 'package:docradar/services/report_service.dart';
import 'package:docradar/services/winrt_ocr_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../support/repo_harness.dart';
import '../support/widget_harness.dart';

const _password = 'Correct-Horse-9';

Future<void> _disposeController(AppController c) async {
  try {
    if (c.isUnlocked) await c.lock();
  } catch (_) {}
  try {
    await c.stopSyncServer();
  } catch (_) {}
  c.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeadlineCalculator', () {
    test('computes calendar/workdays backwards and weekend warnings', () {
      final cal = WorkdayCalculator.empty();
      // 2026-01-01 is Thursday: +10 calendar days = Sunday 11.01.2026.
      final calRes = DeadlineCalculator.calculate(
        start: DateTime(2026, 1, 1),
        count: 10,
        mode: 'calendar',
        calendar: cal,
        today: DateTime(2026, 1, 1),
      );
      expect(calRes.deadline, DateTime(2026, 1, 11));
      expect(calRes.daysLeft, 10);
      expect(calRes.weekendWarning, isNotNull);
      expect(calRes.weekendWarning, contains('выходной'));
      expect(calRes.weekendWarning, contains('09.01.2026'));

      // 5 workdays from Thu 01.01: Fri 2, Mon 5, Tue 6, Wed 7, Thu 8.
      final work = DeadlineCalculator.compute(start: DateTime(2026, 1, 1), count: 5, mode: 'workdays', calendar: cal);
      expect(work, DateTime(2026, 1, 8));

      // Backwards lead time: 10 calendar days before 2026-01-11.
      final back = DeadlineCalculator.compute(start: DateTime(2026, 1, 11), count: 10, backwards: true, calendar: cal);
      expect(back, DateTime(2026, 1, 1));

      // Negative daysLeft for an already past deadline.
      final past = DeadlineCalculator.calculate(
        start: DateTime(2026, 1, 1),
        count: 2,
        today: DateTime(2026, 1, 10),
        calendar: cal,
      );
      expect(past.deadline, DateTime(2026, 1, 3));
      expect(past.daysLeft, -7);
    });
  });

  group('DeadlineCalendar', () {
    test('builds a 42-day Monday-first grid, groups deadlines and picks worst status', () async {
      final t = await openTestRepo(now: () => DateTime(2026, 6, 15, 12));
      addTearDown(t.dispose);
      t.repo.todayProvider = () => DateTime(2026, 6, 15);

      final overdue = await t.repo.createDocument(DocumentDraft(title: 'Просроченный', dueDate: DateTime(2026, 6, 10), bufferDays: const [60, 30, 7, 1]));
      final inWork = await t.repo.createDocument(DocumentDraft(title: 'В работе', dueDate: DateTime(2026, 6, 16), bufferDays: const [60, 30, 7, 1]));
      await t.repo.markinWork(inWork.id);
      final done = await t.repo.createDocument(DocumentDraft(title: 'Исполнен', dueDate: DateTime(2026, 6, 17), bufferDays: const [60, 30, 7, 1]));
      await t.repo.markDone(done.id);
      await t.repo.createDocument(DocumentDraft(title: 'Июльский', dueDate: DateTime(2026, 7, 1), bufferDays: const [60, 30, 7, 1]));
      await t.repo.createDocument(DocumentDraft(title: 'Входящее', dueDate: DateTime(2026, 6, 18), isInbox: true));

      final views = await t.repo.loadAllViews();
      final grid = DeadlineCalendar.buildMonth(views, DateTime(2026, 6, 1));
      expect(grid.length, 42);
      expect(grid.first.date.weekday, DateTime.monday);
      expect(grid.first.date, DateTime(2026, 6, 1));
      expect(grid.first.inMonth, isTrue);
      expect(DeadlineCalendar.monthTitle(DateTime(2026, 6, 1)), 'Июнь 2026');
      expect(DeadlineCalendar.monthShift(DateTime(2026, 1, 1), -1), DateTime(2025, 12, 1));

      final day10 = grid.firstWhere((d) => d.inMonth && d.date.day == 10);
      expect(day10.hasDeadlines, isTrue);
      expect(day10.docs.single.id, overdue.id);
      expect(day10.worstStatus, TrafficStatus.overdue);

      final day16 = grid.firstWhere((d) => d.inMonth && d.date.day == 16);
      expect(day16.docs.map((d) => d.id), [inWork.id]);
      expect(day16.worstStatus, TrafficStatus.inProgress);

      // Done documents and Inbox cards are excluded from the calendar.
      expect(grid.where((d) => d.inMonth && d.docs.any((v) => v.doc.docType == 'done')).isEmpty, isTrue);
      expect(grid.where((d) => d.inMonth && d.date.day == 17).single.hasDeadlines, isFalse);
      expect(grid.where((d) => d.inMonth && d.date.day == 18).single.hasDeadlines, isFalse);
      expect(grid.where((d) => d.inMonth && d.docs.any((v) => v.title == 'Июльский')).isEmpty, isTrue);
    });
  });

  group('DocumentScannerService', () {
    Uint8List samplePng() {
      final im = img.Image(width: 40, height: 20, numChannels: 3);
      for (var y = 0; y < 20; y++) {
        for (var x = 0; x < 40; x++) {
          final black = x >= 8 && x < 24 && y >= 4 && y < 16;
          final v = black ? 0 : 255;
          im.setPixelRgb(x, y, v, v, v);
        }
      }
      return Uint8List.fromList(img.encodePng(im));
    }

    test('Ч/Б filter produces pure black/white pixels and preserves dimensions', () {
      final decoded = img.decodeImage(samplePng())!;
      final filtered = DocumentScannerService.applyScanFilter(decoded);
      expect(filtered.width, 40);
      expect(filtered.height, 20);
      final corner = filtered.getPixel(0, 0);
      expect([corner.r, corner.g, corner.b], [255, 255, 255]);
      final black = filtered.getPixel(10, 10);
      expect([black.r, black.g, black.b], [0, 0, 0]);
      for (final px in filtered) {
        expect(px.r == 0 || px.r == 255, isTrue);
      }
    });

    test('processes pages in isolate, rotates and assembles an A4 PDF', () async {
      final svc = DocumentScannerService();
      final page = await svc.processPage(samplePng(), blackWhite: true);
      expect(page.width, 40);
      expect(page.height, 20);
      expect(page.bytes, isNotEmpty);
      final rotated = await svc.rotatePage(page.bytes);
      expect(rotated.width, 20);
      expect(rotated.height, 40);
      final pdf = await svc.buildPdf([page.bytes, rotated.bytes]);
      expect(pdf.length, greaterThan(800));
      expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-');
      expect(() => svc.buildPdf(const []), throwsArgumentError);
    });
  });

  group('Batch QR labels and home widget plan', () {
    test('QrLabelBuilder builds a multi-label PDF with Cyrillic titles', () async {
      final fonts = await FontService.load();
      final pdf = await QrLabelBuilder.buildBatchSheet([
        QrLabelData(uri: 'docradar://doc/a', title: 'Документ №1', subtitle: 'Паспорт', deadline: DateTime(2027, 1, 10)),
        QrLabelData(uri: 'docradar://doc/b', title: 'Документ №2', subtitle: 'Договор'),
        QrLabelData(uri: 'docradar://doc/c', title: 'Документ №3'),
      ], fonts);
      expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-');
      expect(pdf.length, greaterThan(2000));
    });

    test('NotificationPlan.nearest holds only non-sensitive date/day lines', () async {
      final t = await openTestRepo(now: () => DateTime(2026, 6, 1, 9));
      addTearDown(t.dispose);
      t.repo.todayProvider = () => DateTime(2026, 6, 1);
      await t.repo.createDocument(DocumentDraft(title: 'Секретный загранпаспорт', ownerName: 'Иванов', dueDate: DateTime(2026, 6, 3), bufferDays: const [60, 30, 7, 1]));
      await t.repo.createDocument(DocumentDraft(title: 'Договор аренды', dueDate: DateTime(2026, 6, 20), bufferDays: const [60, 30, 7, 1]));
      final views = await t.repo.loadAllViews();
      final plan = NotificationService.buildPlan(views, now: DateTime(2026, 6, 1, 9));
      expect(plan.nearest, hasLength(2));
      expect(plan.nearest.first, startsWith('03.06.2026'));
      final joined = plan.nearest.join('\n');
      expect(joined, isNot(contains('Секретный')));
      expect(joined, isNot(contains('паспорт')));
      expect(joined, isNot(contains('Иванов')));
      expect(joined, isNot(contains('Договор')));
    });
  });

  group('Audit export', () {
    test('generic table workbook is a valid XLSX with header, rows and summary', () {
      final bytes = XlsxExporter.buildTableWorkbook(
        sheetName: 'Журнал',
        headers: const ['Дата', 'Событие'],
        rows: const [
          ['01.06.2026 10:00', 'Карточка создана'],
          ['02.06.2026 11:30', 'Комментарий'],
        ],
        title: 'Тест',
        generatedAt: DateTime(2026, 6, 2),
      );
      final zip = ZipDecoder().decodeBytes(bytes);
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, contains('xl/worksheets/sheet1.xml'));
      expect(names, contains('xl/workbook.xml'));
      final sheet = utf8.decode(zip.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content as List<int>);
      expect(sheet, contains('Дата'));
      expect(sheet, contains('Событие'));
      expect(sheet, contains('Комментарий'));
    });

    test('ReportService builds audit XLSX and CSV rows', () {
      const svc = ReportService();
      final rows = [
        AuditReportRow(at: DateTime(2026, 6, 1, 9, 5), documentTitle: 'Договор №5', event: 'Комментарий', details: 'text: "Проверено"'),
        AuditReportRow(at: DateTime(2026, 6, 2, 18, 45), documentTitle: 'Паспорт', event: 'Изменён срок', details: 'срок: 01.07.2026'),
      ];
      final csvBytes = svc.buildAuditCsv(rows);
      expect(csvBytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final csv = utf8.decode(csvBytes);
      expect(csv, contains('"01.06.2026 09:05";"Договор №5";"Комментарий"'));
      expect(csv, contains('Проверено'));
      final xlsx = svc.buildAuditXlsx(rows, generatedAt: DateTime(2026, 6, 2));
      final zip = ZipDecoder().decodeBytes(xlsx);
      expect(zip.files.any((f) => f.name == 'xl/worksheets/sheet1.xml'), isTrue);
    });
  });

  group('Backup verification', () {
    test('verifyLocalBackup accepts an intact backup and rejects another DEK', () async {
      final svc = BackupService();
      final crypto = DefaultCryptoService();
      final dek = testDek(5);
      final root = Directory.systemTemp.createTempSync('docradar_verify_');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final vault = Directory(p.join(root.path, 'vault'))..createSync(recursive: true);
      Directory(p.join(vault.path, 'blobs')).createSync(recursive: true);
      File(p.join(vault.path, 'vault_meta.json')).writeAsStringSync(jsonEncode({'vault_id': 'vault-v1', 'vault_kcv': crypto.computeKcv(dek)}));
      File(p.join(vault.path, 'vault.db')).writeAsBytesSync(List<int>.generate(240, (i) => i & 0xff));
      File(p.join(vault.path, 'blobs', 'blob-a.enc')).writeAsBytesSync(utf8.encode('cipher-a'));
      final backup = await svc.createBackup(vaultDir: vault, dek: dek, vaultId: 'vault-v1', dbFileName: 'vault.db', documentsCount: 3);

      final ok = await svc.verifyLocalBackup(backup: backup, dek: dek, workDir: Directory(p.join(root.path, 'work_ok')));
      expect(ok.ok, isTrue);
      expect(ok.filesVerified, greaterThanOrEqualTo(3));
      expect(ok.error, isNull);

      final mismatch = await svc.verifyLocalBackup(backup: backup, dek: testDek(9), workDir: Directory(p.join(root.path, 'work_bad')));
      expect(mismatch.ok, isFalse);
      expect(mismatch.error, contains('другим хранилищем'));

      // A missing file is reported, not thrown.
      final missing = await svc.verifyLocalBackup(backup: File(p.join(root.path, 'nope.drbackup')), dek: dek, workDir: Directory(p.join(root.path, 'work_missing')));
      expect(missing.ok, isFalse);
      expect(missing.sizeBytes, 0);
    });
  });

  group('Windows.Media.Ocr bridge', () {
    test('normalizes CRLF/BOM output and decodes the encoded script as UTF-16LE', () async {
      final codeUnits = <int>[];
      final raw = base64.decode(WindowsOcrBridge.encodedCommand);
      for (var i = 0; i + 1 < raw.length; i += 2) {
        codeUnits.add(raw[i] | (raw[i + 1] << 8));
      }
      final script = String.fromCharCodes(codeUnits);
      expect(script, contains('Windows.Media.Ocr.OcrEngine'));
      expect(script, contains('DOCRADAR_OCR_IMAGE'));

      String? seenImage;
      String? seenLang;
      final bridge = WindowsOcrBridge(runProcess: (exe, args, env) async {
        seenImage = env['DOCRADAR_OCR_IMAGE'];
        seenLang = env['DOCRADAR_OCR_LANG'];
        expect(exe, 'powershell.exe');
        expect(args, contains('-EncodedCommand'));
        return ProcessResult(1, 0, '\uFEFFПроверка OCR\r\nDocument 2026\r\n', '');
      });
      final tmp = File(p.join(Directory.systemTemp.createTempSync('docradar_ocr_').path, 'page.png'))..writeAsBytesSync([1, 2, 3]);
      addTearDown(() {
        try {
          tmp.parent.deleteSync(recursive: true);
        } catch (_) {}
      });
      if (bridge.isSupported) {
        expect(await bridge.recognizeFile(tmp), 'Проверка OCR\nDocument 2026');
        expect(seenImage, tmp.path);
        expect(seenLang, 'ru-RU');
      }

      final failing = WindowsOcrBridge(runProcess: (_, __, ___) async => ProcessResult(1, 4, '', 'no engine'));
      if (failing.isSupported) {
        expect(await failing.recognizeFile(tmp), isNull);
      }
      final missing = WindowsOcrBridge(runProcess: (_, __, ___) async => ProcessResult(1, 0, 'ok', ''));
      if (missing.isSupported) {
        expect(await missing.recognizeFile(File('${tmp.path}.missing')), isNull);
      }
    });

    test('OcrService describes the Windows engine and Android plugin args are configured', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final svc = OcrService(tempDirProvider: () async => Directory.systemTemp);
      final desc = await svc.describeEngine();
      if (Platform.isWindows) {
        expect(desc, contains('Windows.Media.Ocr'));
        expect(await svc.imageEngineAvailable, isTrue);
      }
      // The mobile branch is not active in VM tests, but the helper files must
      // be bundled and listed in tessdata_config.json.
      final cfg = jsonDecode(File('assets/tessdata_config.json').readAsStringSync()) as Map<String, dynamic>;
      expect((cfg['files'] as List).cast<String>(), containsAll(['rus.traineddata', 'eng.traineddata']));
      for (final f in (cfg['files'] as List).cast<String>()) {
        expect(File('assets/tessdata/$f').existsSync(), isTrue);
        expect(File('assets/tessdata/$f').lengthSync(), greaterThan(1024 * 1024));
      }
      expect(AppHelp.ocrSteps.any((e) => e.description.contains('Windows.Media.Ocr')), isTrue);
    });
  });

  group('New repository & controller features', () {
    test('duplicate file groups, logical card groups and append-only comments', () async {
      final t = await openTestRepo(name: 'dups', now: () => DateTime(2026, 6, 1, 10));
      addTearDown(t.dispose);
      final a = await t.repo.createDocument(DocumentDraft(title: 'Договор A', docNumber: '45', issueDate: DateTime(2026, 2, 12)));
      final b = await t.repo.createDocument(DocumentDraft(title: 'Договор B', docNumber: ' 45 ', issueDate: DateTime(2026, 2, 12)));
      await t.repo.createDocument(DocumentDraft(title: 'Уникальный', docNumber: '99', issueDate: DateTime(2026, 2, 12)));

      final cards = await t.repo.duplicateCardGroups();
      expect(cards, hasLength(1));
      expect(cards.single.views.map((v) => v.id).toSet(), {a.id, b.id});

      final payload = Uint8List.fromList(List<int>.generate(512, (i) => (i * 11) & 0xff));
      final att1 = await t.repo.addAttachmentBytes(a.id, payload, filename: 'scan.txt');
      await t.repo.addExistingAttachmentToDocument(b.id, att1.attachment!.id);
      final files = await t.repo.duplicateFileGroups();
      expect(files, hasLength(1));
      expect(files.single.attachments, hasLength(2));
      expect(files.single.views.keys.toSet(), {a.id, b.id});
      expect(files.single.sha256, att1.attachment!.sha256Hash);

      await t.repo.addComment(a.id, '  Проверен оригинал  ');
      expect(() => t.repo.addComment(a.id, '   '), throwsFormatException);
      final audit = await t.repo.auditFor(a.id);
      final comment = audit.firstWhere((e) => e.eventType == 'comment');
      expect(comment.payloadJson, contains('Проверен оригинал'));
    });

    test('controller: custom card templates persist, comments/OCR queue work', () async {
      final root = Directory.systemTemp.createTempSync('docradar_new_features_');
      final c = newTestController(root);
      await c.init();
      expect(await c.createVault(_password), isNotNull);
      c.acknowledgeRecoveryKey();
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      final bundled = c.templates.length;
      expect(bundled, greaterThanOrEqualTo(12));
      final tpl = await c.saveCardTemplate(
        name: 'Мой шаблон',
        docType: 'correspondence',
        category: 'Письма',
        titleHint: 'Запрос ведомства',
        icon: 'mail',
        defaultLeadTimeDays: 5,
        defaultBufferDays: const [14, 7, 2],
        estimatedCost: 1200,
        keyword: 'ЗАПРОС',
      );
      expect(tpl.id.startsWith('tpl_'), isFalse);
      expect(c.templates.length, bundled + 1);
      expect(c.templates.last.name, 'Мой шаблон');

      // Custom template survives lock/unlock because it lives in saved_presets.
      await c.lock();
      expect(await c.unlock(_password), isTrue);
      expect(c.templates.any((t) => t.id == tpl.id && t.category == 'Письма'), isTrue);
      await expectLater(
        c.saveCardTemplate(id: 'tpl_passport', name: 'X', docType: 'standard', category: 'Y', titleHint: 'Z'),
        throwsStateError,
      );
      await c.deleteCardTemplate(tpl.id);
      expect(c.templates.length, bundled);
      await c.deleteCardTemplate('tpl_passport'); // bundled: no-op
      expect(c.templates.length, bundled);

      final doc = await c.repo.createDocument(const DocumentDraft(title: 'Документ с комментарием'));
      await c.addDocumentComment(doc.id, 'Связаться с исполнителем');
      expect((await c.repo.auditFor(doc.id)).any((e) => e.eventType == 'comment'), isTrue);

      final att = await c.repo.addAttachmentBytes(doc.id, Uint8List.fromList(utf8.encode('просто текст')), filename: 'note.txt');
      await c.refresh();
      expect(c.pendingOcrAttachments.map((a) => a.id), contains(att.attachment!.id));
      final processed = await c.runPendingOcr();
      expect(processed, 1);
      await c.refresh();
      expect(c.pendingOcrAttachments.any((a) => a.id == att.attachment!.id), isFalse);
      expect(c.notificationsScheduled, greaterThanOrEqualTo(0));
    });
  });
}
