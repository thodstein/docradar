import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/calendar/workday_calculator.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/utils/clipboard_guard.dart';
import 'package:docradar/features/reports/xlsx_exporter.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/backup_service.dart';
import 'package:docradar/services/notification_service.dart';
import 'package:docradar/services/pdf_render_service.dart';
import 'package:docradar/services/vault_health_service.dart';
import 'package:docradar/services/watch_folder_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../support/repo_harness.dart';

Future<void> _waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 10), String reason = 'condition'}) async {
  final sw = Stopwatch()..start();
  while (!condition()) {
    if (sw.elapsed > timeout) fail('Timed out waiting for $reason');
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

Future<File> _craftBackup({
  required Directory dir,
  required Uint8List dek,
  required String vaultId,
  required Map<String, List<int>> files,
}) async {
  final crypto = DefaultCryptoService();
  final archive = Archive();
  files.forEach((name, bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes)));
  final zipBytes = ZipEncoder().encodeBytes(archive);
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final payload = File(p.join(dir.path, 'craft_payload_$stamp.zip'));
  await payload.writeAsBytes(zipBytes, flush: true);
  final enc = File(p.join(dir.path, 'craft_payload_$stamp.enc'));
  final key = crypto.hkdf(dek, 'backup');
  await crypto.encryptFile(payload, enc, key, 'backup-$vaultId');
  final meta = utf8.encode(jsonEncode({'vault_id': vaultId}));
  final header = <int>[
    0x44, 0x52, 0x42, 0x4b,
    meta.length >> 24 & 0xff, meta.length >> 16 & 0xff, meta.length >> 8 & 0xff, meta.length & 0xff,
    ...meta,
  ];
  final out = File(p.join(dir.path, 'crafted_$stamp.drbackup'));
  final sink = out.openWrite();
  sink.add(header);
  await sink.addStream(enc.openRead());
  await sink.flush();
  await sink.close();
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationService quiet hours', () {
    test('isQuiet handles windows across midnight and daytime windows', () {
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 23, 30), enabled: true, startHour: 23, endHour: 8), isTrue);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 2, 0), enabled: true, startHour: 23, endHour: 8), isTrue);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 7, 59), enabled: true, startHour: 23, endHour: 8), isTrue);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 8, 0), enabled: true, startHour: 23, endHour: 8), isFalse);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 12, 0), enabled: true, startHour: 23, endHour: 8), isFalse);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 23, 30)), isFalse, reason: 'disabled by default');
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 13, 30), enabled: true, startHour: 13, endHour: 14), isTrue);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 14, 0), enabled: true, startHour: 13, endHour: 14), isFalse);
      expect(NotificationService.isQuiet(DateTime(2026, 6, 1, 13, 0), enabled: true, startHour: 13, endHour: 13), isFalse, reason: 'empty window');
    });

    test('adjustForQuiet moves into the end of the quiet window only', () {
      final late = DateTime(2026, 6, 1, 23, 30);
      expect(NotificationService.adjustForQuiet(late, enabled: true, startHour: 23, endHour: 8), DateTime(2026, 6, 2, 8, 0));
      final early = DateTime(2026, 6, 1, 7, 15);
      expect(NotificationService.adjustForQuiet(early, enabled: true, startHour: 23, endHour: 8), DateTime(2026, 6, 1, 8, 0));
      final daytime = DateTime(2026, 6, 1, 12, 0);
      expect(NotificationService.adjustForQuiet(daytime, enabled: true, startHour: 23, endHour: 8), daytime);
      expect(NotificationService.adjustForQuiet(late, enabled: false, startHour: 23, endHour: 8), late);
    });
  });

  group('NotificationService.buildPlan', () {
    // Monday 2026-06-01 08:00 local. bufferDays [60, 30, 7, 1]:
    // left <= 0 overdue, <= 7 critical, <= 30 warning, otherwise ok.
    final now = DateTime(2026, 6, 1, 8, 0);

    late TestRepo t;
    setUp(() async {
      t = await openTestRepo(now: () => now);
      t.repo.todayProvider = () => DateTime(2026, 6, 1);
    });
    tearDown(() => t.dispose());

    test('computes traffic counts and ignores inbox / deleted / done documents', () async {
      final overdue = await t.repo.createDocument(DocumentDraft(title: 'Просрочено', dueDate: DateTime(2026, 5, 20)));
      final critical = await t.repo.createDocument(DocumentDraft(title: 'Критично', dueDate: DateTime(2026, 6, 3)));
      final warning = await t.repo.createDocument(DocumentDraft(title: 'Скоро', dueDate: DateTime(2026, 6, 10)));
      final ok = await t.repo.createDocument(DocumentDraft(title: 'Далеко', dueDate: DateTime(2026, 12, 1)));
      final done = await t.repo.createDocument(DocumentDraft(title: 'Исполнено', dueDate: DateTime(2026, 5, 1), statusOverride: 'done'));
      final inbox = await t.repo.createDocument(DocumentDraft(title: 'Входящее', dueDate: DateTime(2026, 5, 1), isInbox: true));
      final deleted = await t.repo.createDocument(DocumentDraft(title: 'Удалено', dueDate: DateTime(2026, 5, 1)));
      await t.repo.softDeleteDocument(deleted.id);
      final letter = await t.repo.createDocument(DocumentDraft(title: 'Письмо', docType: 'correspondence', dueDate: DateTime(2026, 12, 15)));
      final custody = await t.repo.createDocument(DocumentDraft(
        title: 'Оригинал у Петрова',
        dueDate: DateTime(2026, 12, 20),
        custodyStatus: 'handed_out',
        custodyHolder: 'Петров',
        custodyGivenAt: DateTime(2026, 5, 10),
        custodyReturnDue: DateTime(2026, 5, 25),
      ));
      final lead = await t.repo.createDocument(DocumentDraft(
        title: 'Подача с запасом',
        dueDate: DateTime(2026, 6, 20),
        leadTimeDays: 10,
      ));

      final views = await t.repo.loadAllViews();
      expect(views.firstWhere((v) => v.id == overdue.id).status, TrafficStatus.overdue);
      expect(views.firstWhere((v) => v.id == critical.id).status, TrafficStatus.critical);
      expect(views.firstWhere((v) => v.id == warning.id).status, TrafficStatus.warning);
      expect(views.firstWhere((v) => v.id == ok.id).status, TrafficStatus.ok);
      expect(views.firstWhere((v) => v.id == done.id).status, TrafficStatus.done);

      final plan = NotificationService.buildPlan(views, now: now, reminderDaysBefore: 3);

      expect(plan.overdue, 1, reason: 'inbox/deleted/done must not count as overdue');
      expect(plan.critical, 1);
      expect(plan.warning, 2, reason: 'warning doc + lead-time doc with 19 days left');
      expect(plan.overdueCustody, 1);
      expect(plan.unansweredLetters, 1);
      expect(plan.urgentSummary, 'просрочено: 1 · срочно: 1 · скоро срок: 2 · не возвращены оригиналы: 1');

      // Morning digest: 21 one-shot workday notifications, ids 9000..9020.
      final digest = plan.items.where((i) => i.id >= NotificationService.digestId && i.id < NotificationService.digestId + 21).toList();
      expect(digest, hasLength(21));
      final cal = WorkdayCalculator.empty();
      for (final d in digest) {
        expect(d.payload, NotificationService.digestPayload);
        expect(d.at.hour, 9);
        expect(d.at.minute, 0);
        expect(d.at.isAfter(now), isTrue);
        expect(cal.isWorkday(d.at), isTrue, reason: 'digest only on working days');
        expect(d.title, 'DocRadar · сводка по срокам');
      }
      expect(digest.first.at, DateTime(2026, 6, 1, 9, 0));
      expect(digest.map((d) => d.id).toSet(), hasLength(21));
      expect(digest.first.body, contains('Просрочено: 1'));
      expect(digest.first.body, contains('Срочно: 1'));
      expect(digest.first.body, contains('Скоро срок: 2'));
      expect(digest.first.body, contains('Не возвращены оригиналы: 1'));

      List<PlannedNotification> forDoc(String id) => plan.items.where((i) => i.payload == 'docradar://doc/$id').toList();

      // Overdue docs have no future due-day reminder (deadline already passed).
      expect(forDoc(overdue.id), isEmpty);
      expect(forDoc(done.id), isEmpty);
      expect(forDoc(inbox.id), isEmpty);
      expect(forDoc(deleted.id), isEmpty);

      // Warning (due 2026-06-10): due-day + 3-day advance reminder.
      final warnItems = forDoc(warning.id);
      expect(warnItems.map((i) => i.title), containsAll(['Срок сегодня: Скоро', 'Напоминание о сроке: Скоро']));
      final dueItem = warnItems.firstWhere((i) => i.title == 'Срок сегодня: Скоро');
      expect(dueItem.at, DateTime(2026, 6, 10, 9, 0));
      expect(dueItem.body, contains('Документ со сроком'));
      final reminderItem = warnItems.firstWhere((i) => i.title.startsWith('Напоминание'));
      expect(reminderItem.at, DateTime(2026, 6, 7, 9, 0));
      expect(reminderItem.body, contains('Осталось 3 дня'));

      // Critical (due 2026-06-03): reminder day would be in the past → only due-day.
      final critItems = forDoc(critical.id);
      expect(critItems.map((i) => i.title), ['Срок сегодня: Критично']);
      expect(critItems.single.at, DateTime(2026, 6, 3, 9, 0));

      // Ok (due 2026-12-01): both notifications.
      expect(forDoc(ok.id).map((i) => i.title), containsAll(['Срок сегодня: Далеко', 'Напоминание о сроке: Далеко']));

      // Lead-time reminder: due 2026-06-20 minus 10 days = submit by 2026-06-10.
      final leadItems = forDoc(lead.id);
      final submitItem = leadItems.firstWhere((i) => i.title.startsWith('Пора подать документ'));
      expect(submitItem.at, DateTime(2026, 6, 10, 9, 0));
      expect(submitItem.body, contains('Подать не позднее 10.06.2026'));
      expect(submitItem.body, contains('запас 10 дней'));

      // Custody return reminder (overdue → shown today at 09:00).
      final custodyItems = forDoc(custody.id);
      expect(custodyItems.any((i) => i.title == 'Просрочен возврат оригинала: Оригинал у Петрова'), isTrue);
      final custodyItem = custodyItems.firstWhere((i) => i.title.startsWith('Просрочен возврат'));
      expect(custodyItem.at, DateTime(2026, 6, 1, 9, 0));
      expect(custodyItem.body, contains('У: Петров'));
      expect(custodyItem.body, contains('вернуть 25.05.2026'));

      // Letter still gets its deadline reminders.
      expect(forDoc(letter.id), isNotEmpty);
      // All item ids are unique.
      expect(plan.items.map((i) => i.id).toSet(), hasLength(plan.items.length));
    });

    test('empty registry yields only digest items and no urgent summary', () {
      final plan = NotificationService.buildPlan(const [], now: now);
      expect(plan.urgentSummary, isNull);
      expect(plan.overdue + plan.critical + plan.warning + plan.overdueCustody + plan.unansweredLetters, 0);
      expect(plan.items, hasLength(21));
      expect(plan.items.every((i) => i.payload == NotificationService.digestPayload), isTrue);

      final noDigest = NotificationService.buildPlan(const [], now: now, digestEnabled: false);
      expect(noDigest.items, isEmpty);
    });

    test('quiet hours shift digest and reminders to the end of the window', () async {
      final doc = await t.repo.createDocument(DocumentDraft(title: 'Тихий', dueDate: DateTime(2026, 6, 4)));
      final views = await t.repo.loadAllViews();
      final plan = NotificationService.buildPlan(
        views,
        now: now,
        digestHour: 23,
        digestMinute: 30,
        quietHoursEnabled: true,
        quietStartHour: 23,
        quietEndHour: 8,
      );
      final digest = plan.items.where((i) => i.id >= NotificationService.digestId && i.id < NotificationService.digestId + 21).toList();
      expect(digest, hasLength(21));
      for (final d in digest) {
        expect(d.at.hour, 8);
        expect(d.at.isAfter(now), isTrue);
      }
      expect(digest.first.at, DateTime(2026, 6, 2, 8, 0));
      final docItems = plan.items.where((i) => i.payload == 'docradar://doc/${doc.id}').toList();
      expect(docItems, isNotEmpty);
      for (final i in docItems) {
        expect(i.at.hour >= 23 || i.at.hour < 8, isFalse, reason: '${i.title} at ${i.at}');
      }
    });

    test('advanced flags disable lead-time, custody and per-document reminders', () async {
      final custody = await t.repo.createDocument(DocumentDraft(
        title: 'Оригинал',
        dueDate: DateTime(2026, 12, 1),
        custodyStatus: 'handed_out',
        custodyHolder: 'Петров',
        custodyReturnDue: DateTime(2026, 5, 25),
      ));
      final lead = await t.repo.createDocument(DocumentDraft(
        title: 'С запасом',
        dueDate: DateTime(2026, 6, 20),
        leadTimeDays: 10,
      ));
      final views = await t.repo.loadAllViews();
      final plan = NotificationService.buildPlan(
        views,
        now: now,
        reminderDaysBefore: 0,
        leadTimeAlerts: false,
        custodyAlerts: false,
      );
      final titles = plan.items.map((i) => i.title).toList();
      expect(titles.any((x) => x.startsWith('Пора подать')), isFalse);
      expect(titles.any((x) => x.contains('оригинал')), isFalse);
      expect(titles.any((x) => x.startsWith('Напоминание о сроке')), isFalse);
      expect(plan.items.any((i) => i.payload == 'docradar://doc/${lead.id}' && i.title.startsWith('Срок сегодня')), isTrue);
      // Counters still reflect the data.
      expect(plan.overdueCustody, 1);
      expect(plan.items.any((i) => i.payload == 'docradar://doc/${custody.id}' && i.title.startsWith('Срок сегодня')), isTrue);
    });
  });

  group('ClipboardGuard', () {
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      ClipboardGuard.reset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      ClipboardGuard.reset();
    });

    List<String> copiedTexts() => calls
        .where((c) => c.method == 'Clipboard.setData')
        .map((c) => ((c.arguments as Map)['text'] ?? '').toString())
        .toList();

    test('copy remembers the app copy and lock clears only what the app copied', () async {
      ClipboardGuard.reset();
      expect(ClipboardGuard.hasAppCopied, isFalse);
      await ClipboardGuard.clearIfAppCopied();
      expect(calls, isEmpty, reason: 'must not wipe a clipboard we never wrote');

      await ClipboardGuard.copy('Иванов Иван · паспорт 75 1234567');
      expect(ClipboardGuard.hasAppCopied, isTrue);
      expect(copiedTexts(), ['Иванов Иван · паспорт 75 1234567']);

      await ClipboardGuard.clearIfAppCopied();
      expect(ClipboardGuard.hasAppCopied, isFalse);
      expect(copiedTexts(), ['Иванов Иван · паспорт 75 1234567', '']);

      // Second lock does not touch the clipboard again.
      await ClipboardGuard.clearIfAppCopied();
      expect(copiedTexts(), hasLength(2));
    });

    test('clearIfAppCopied swallows platform errors and still resets the flag', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        if (call.method == 'Clipboard.setData' && ((call.arguments as Map)['text'] ?? '') == '') {
          throw PlatformException(code: 'clipboard_unavailable');
        }
        return null;
      });
      await ClipboardGuard.copy('секрет');
      await ClipboardGuard.clearIfAppCopied();
      expect(ClipboardGuard.hasAppCopied, isFalse);
    });
  });

  group('WatchFolderService', () {
    test('supported extension filter', () {
      expect(WatchFolderService.isSupported(File('scan.PDF')), isTrue);
      expect(WatchFolderService.isSupported(File('photo.JPG')), isTrue);
      expect(WatchFolderService.isSupported(File('act.docx')), isTrue);
      expect(WatchFolderService.isSupported(File('table.xlsx')), isTrue);
      expect(WatchFolderService.isSupported(File(r'~$act.docx')), isFalse, reason: 'Office lock file');
      expect(WatchFolderService.isSupported(File('.hidden.pdf')), isFalse);
      expect(WatchFolderService.isSupported(File('setup.exe')), isFalse);
      expect(WatchFolderService.isSupported(File('README')), isFalse);
    });

    test('imports pre-existing files, moves them to _imported, resolves name clashes', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_watch_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final folder = Directory(p.join(dir.path, 'incoming'))..createSync(recursive: true);
      await File(p.join(folder.path, 'scan.pdf')).writeAsString('pdf-bytes', flush: true);
      await File(p.join(folder.path, r'~$lock.docx')).writeAsString('lock', flush: true);
      await File(p.join(folder.path, 'ignored.exe')).writeAsString('exe', flush: true);

      final seen = <String>[];
      final svc = WatchFolderService();
      addTearDown(svc.stop);
      await svc.start(folderPath: folder.path, onFile: (f) async {
        seen.add(p.basename(f.path));
        return true;
      });
      expect(svc.isRunning, isTrue);
      expect(svc.folderPath, folder.path);

      final imported = Directory(p.join(folder.path, '_imported'));
      await _waitFor(() => File(p.join(imported.path, 'scan.pdf')).existsSync(), reason: 'scan.pdf moved to _imported');
      expect(seen, ['scan.pdf']);
      expect(File(p.join(folder.path, 'scan.pdf')).existsSync(), isFalse);
      expect(File(p.join(folder.path, r'~$lock.docx')).existsSync(), isTrue, reason: 'unsupported files are left alone');
      expect(File(p.join(folder.path, 'ignored.exe')).existsSync(), isTrue);

      // A second file with the same name is moved under a timestamped name.
      await File(p.join(folder.path, 'scan.pdf')).writeAsString('second', flush: true);
      await svc.scanNow();
      await _waitFor(
        () => imported.listSync().whereType<File>().any((f) => p.basename(f.path).startsWith('scan_') && f.path.endsWith('.pdf')),
        reason: 'second scan.pdf moved under unique name',
      );
      expect(seen, ['scan.pdf', 'scan.pdf']);

      await svc.stop();
      expect(svc.isRunning, isFalse);
      expect(svc.folderPath, isNull);
    });

    test('keep leaves source, delete removes it, failed import keeps source', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_watch2_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      // keep
      final keepDir = Directory(p.join(dir.path, 'keep'))..createSync(recursive: true);
      final kept = File(p.join(keepDir.path, 'keep.jpg'))..writeAsStringSync('jpg');
      var calls = 0;
      final keepSvc = WatchFolderService();
      addTearDown(keepSvc.stop);
      await keepSvc.start(folderPath: keepDir.path, action: 'keep', onFile: (f) async {
        calls++;
        return true;
      });
      await _waitFor(() => calls == 1, reason: 'keep callback');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(kept.existsSync(), isTrue);
      await keepSvc.stop();

      // delete
      final delDir = Directory(p.join(dir.path, 'delete'))..createSync(recursive: true);
      final doomed = File(p.join(delDir.path, 'del.docx'))..writeAsStringSync('docx');
      calls = 0;
      final delSvc = WatchFolderService();
      addTearDown(delSvc.stop);
      await delSvc.start(folderPath: delDir.path, action: 'delete', onFile: (f) async {
        calls++;
        return true;
      });
      await _waitFor(() => calls == 1 && !doomed.existsSync(), reason: 'delete source after import');
      await delSvc.stop();

      // onFile returns false → source stays
      final failDir = Directory(p.join(dir.path, 'fail'))..createSync(recursive: true);
      final rejected = File(p.join(failDir.path, 'rejected.pdf'))..writeAsStringSync('pdf');
      calls = 0;
      final failSvc = WatchFolderService();
      addTearDown(failSvc.stop);
      await failSvc.start(folderPath: failDir.path, onFile: (f) async {
        calls++;
        return false;
      });
      await _waitFor(() => calls == 1, reason: 'rejected callback');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(rejected.existsSync(), isTrue);
      expect(Directory(p.join(failDir.path, '_imported')).existsSync(), isFalse);
      await failSvc.stop();
    });
  });

  group('VaultHealthService', () {
    const svc = VaultHealthService();

    test('healthy vault reports sizes, availability and no issues', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final dbFile = await writeTempFile(t.dir, 'vault.db', List<int>.filled(256, 7));
      final doc = await t.repo.createDocument(const DocumentDraft(title: 'Договор'));
      final bytes = utf8.encode('содержимое вложения для проверки');
      final att = (await t.repo.addAttachmentBytes(doc.id, bytes, filename: 'dogovor.txt')).attachment!;
      final blobSize = t.blobs.blobFile(att.blobUuid).lengthSync();

      final progress = <double>[];
      final report = await svc.run(repo: t.repo, dbFile: dbFile, blobsDir: t.blobs.blobsDir, onProgress: (f, _) => progress.add(f));

      expect(report.isHealthy, isTrue);
      expect(report.issues, isEmpty);
      expect(progress, isNotEmpty);
      expect(progress.last, 1.0);
      expect(report.dbSizeBytes, 256);
      expect(report.blobFiles, 1);
      expect(report.attachmentsTotal, 1);
      expect(report.attachmentsAvailable, 1);
      expect(report.attachmentsMissing, 0);
      expect(report.blobsIntegrityFailed, isEmpty);
      expect(report.thumbsFailed, isEmpty);
      expect(report.orphanBlobs, isEmpty);
      expect(report.staleParts, isEmpty);
      expect(report.originalBytes, bytes.length);
      expect(report.encryptedBlobBytes, blobSize);
      expect(report.storageRatio, closeTo(blobSize / bytes.length, 1e-9));
      expect(report.trashDocuments, 0);
      expect(report.trashActionItems, 0);
      expect(report.expiredTombstones, 0);
      expect(report.auditRecords, greaterThan(0));
      expect(report.checkedAt, isA<DateTime>());
    });

    test('detects missing, corrupted, orphaned, stale, bad thumbs and trash tombstones', () async {
      final t = await openTestRepo();
      addTearDown(t.dispose);
      final dbFile = await writeTempFile(t.dir, 'vault.db', List<int>.filled(64, 1));

      // 1) Corrupted ciphertext (flip a byte in the payload).
      final dCorrupt = await t.repo.createDocument(const DocumentDraft(title: 'Повреждённый'));
      final aCorrupt = (await t.repo.addAttachmentBytes(dCorrupt.id, utf8.encode('corrupt me please'), filename: 'c.txt')).attachment!;
      final corruptFile = t.blobs.blobFile(aCorrupt.blobUuid);
      final corruptBytes = Uint8List.fromList(corruptFile.readAsBytesSync());
      corruptBytes[corruptBytes.length ~/ 2] ^= 0xff;
      corruptFile.writeAsBytesSync(corruptBytes);

      // 2) Missing blob file.
      final dMissing = await t.repo.createDocument(const DocumentDraft(title: 'Потерянный'));
      final aMissing = (await t.repo.addAttachmentBytes(dMissing.id, utf8.encode('will be deleted'), filename: 'm.txt')).attachment!;
      t.blobs.blobFile(aMissing.blobUuid).deleteSync();

      // 3) Broken thumbnail for a valid attachment.
      final dThumb = await t.repo.createDocument(const DocumentDraft(title: 'С миниатюрой'));
      final aThumb = (await t.repo.addAttachmentBytes(dThumb.id, utf8.encode('valid payload with thumb'), filename: 't.txt')).attachment!;
      const badThumbUuid = '11111111-2222-4333-8444-555555555555';
      t.blobs.blobFile(badThumbUuid).parent.createSync(recursive: true);
      t.blobs.blobFile(badThumbUuid).writeAsBytesSync(utf8.encode('not a DRB1 blob'));
      await t.db.customStatement('UPDATE attachments SET thumb_blob_uuid = ? WHERE id = ?', [badThumbUuid, aThumb.id]);

      // 4) Orphan blob + stale .part file.
      const orphanUuid = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
      t.blobs.blobFile(orphanUuid).writeAsBytesSync(utf8.encode('orphan'));
      File('${t.blobs.blobFile('cccccccc-cccc-4ccc-8ccc-cccccccccccc').path}.part').writeAsBytesSync(utf8.encode('partial'));

      // 5) Trash: one fresh doc, one action item, one expired tombstone (>90 days).
      final freshTrash = await t.repo.createDocument(const DocumentDraft(title: 'Свежая корзина'));
      await t.repo.softDeleteDocument(freshTrash.id);
      final itemDoc = await t.repo.createDocument(const DocumentDraft(title: 'С пунктом', docType: 'prescription'));
      final item = await t.repo.addActionItem(itemDoc.id, description: 'Пункт', dueDate: DateTime(2026, 7, 1));
      await t.repo.deleteActionItem(item.id);
      final expired = await t.repo.createDocument(const DocumentDraft(title: 'Просроченная корзина'));
      await t.repo.softDeleteDocument(expired.id);
      final oldMs = DateTime.now().subtract(const Duration(days: 120)).millisecondsSinceEpoch;
      await t.db.customStatement('UPDATE documents SET deleted_at = ? WHERE id = ?', [oldMs, expired.id]);

      final report = await svc.run(repo: t.repo, dbFile: dbFile, blobsDir: t.blobs.blobsDir);

      expect(report.isHealthy, isFalse);
      expect(report.attachmentsMissing, 1);
      expect(report.blobsIntegrityFailed, [aCorrupt.blobUuid]);
      expect(report.thumbsFailed, [badThumbUuid]);
      expect(report.orphanBlobs, [orphanUuid]);
      expect(report.staleParts, ['${p.basename(t.blobs.blobFile('cccccccc-cccc-4ccc-8ccc-cccccccccccc').path)}.part']);
      expect(report.issues, hasLength(5));
      expect(report.issues.join('\n'), contains('Нет локально файлов: 1'));
      expect(report.issues.join('\n'), contains('Повреждены файлы: 1'));
      expect(report.issues.join('\n'), contains('Повреждены миниатюры: 1'));
      expect(report.issues.join('\n'), contains('Осиротевшие файлы: 1'));
      expect(report.issues.join('\n'), contains('Незавершённые загрузки: 1'));
      expect(report.trashDocuments, 2);
      expect(report.trashActionItems, 1);
      expect(report.expiredTombstones, 1);
      expect(report.attachmentsAvailable, 2);
      expect(report.attachmentsTotal, 3);
      // encrypted bytes only include existing files' blobs (valid ones).
      expect(report.encryptedBlobBytes, greaterThan(0));
      expect(report.originalBytes, greaterThan(0));
      expect(report.blobFiles, 4, reason: 'corrupt + valid + bad thumb + orphan .enc files on disk');
    });
  });

  group('BackupService encrypted backup', () {
    final svc = BackupService();
    final crypto = DefaultCryptoService();
    final dek = testDek(5);

    Future<Directory> makeVault(String name) async {
      final root = Directory.systemTemp.createTempSync('docradar_backup_$name');
      final vault = Directory(p.join(root.path, 'vault'))..createSync(recursive: true);
      Directory(p.join(vault.path, 'blobs')).createSync(recursive: true);
      File(p.join(vault.path, 'vault_meta.json')).writeAsStringSync('{"vault_id":"vault-b1"}');
      File(p.join(vault.path, 'vault.db')).writeAsBytesSync(List<int>.generate(300, (i) => i & 0xff));
      File(p.join(vault.path, 'vault.db-wal')).writeAsBytesSync(List<int>.filled(40, 9));
      File(p.join(vault.path, 'blobs', 'blob-a.enc')).writeAsBytesSync(utf8.encode('cipher-a-marker'));
      File(p.join(vault.path, 'blobs', 'blob-b.enc')).writeAsBytesSync(List<int>.generate(90, (i) => (i * 3) & 0xff));
      File(p.join(vault.path, 'blobs', 'not-a-blob.txt')).writeAsStringSync('ignored');
      return vault;
    }

    test('creates DRBK backup with no plaintext, verifies manifest checksums and restores safely', () async {
      final vault = await makeVault('main');
      final root = vault.parent;
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      final stages = <String>[];
      final backup = await svc.createBackup(
        vaultDir: vault,
        dek: dek,
        vaultId: 'vault-b1',
        dbFileName: 'vault.db',
        documentsCount: 7,
        onStage: stages.add,
      );
      expect(stages, isNotEmpty);
      expect(p.dirname(backup.path), p.join(vault.path, 'backups'));
      expect(p.basename(backup.path), matches(RegExp(r'^docradar-\d{8}-\d{6}\.drbackup$')));

      final rawBytes = backup.readAsBytesSync();
      expect(rawBytes.sublist(0, 4), [0x44, 0x52, 0x42, 0x4b]);
      final header = svc.readHeader(rawBytes);
      expect(header.meta['vault_id'], 'vault-b1');
      final rawLatin = latin1.decode(rawBytes, allowInvalid: true);
      expect(rawLatin.contains('cipher-a-marker'), isFalse, reason: 'blobs are encrypted inside the payload');
      expect(rawLatin.contains('vault.db'), isFalse, reason: 'file names are encrypted inside the payload');

      // Wrong password/DEK cannot decrypt the payload.
      await expectLater(
        svc.unpackBackup(backup: backup, dek: testDek(99), workDir: Directory(p.join(root.path, 'wrong'))),
        throwsA(isA<BackupException>()),
      );

      // Tampered ciphertext is rejected.
      final tampered = File(p.join(root.path, 'tampered.drbackup'));
      final tBytes = Uint8List.fromList(rawBytes);
      tBytes[header.payloadOffset + 40] ^= 0xff;
      tampered.writeAsBytesSync(tBytes);
      await expectLater(
        svc.unpackBackup(backup: tampered, dek: dek, workDir: Directory(p.join(root.path, 'tampered'))),
        throwsA(isA<BackupException>()),
      );

      // Unpack: manifest format 2, documents count and SHA-256 checksums match.
      final workDir = Directory(p.join(root.path, 'unpack'));
      final unpacked = await svc.unpackBackup(backup: backup, dek: dek, workDir: workDir);
      expect(File(p.join(unpacked.path, 'vault.db')).existsSync(), isTrue);
      expect(File(p.join(unpacked.path, 'vault.db-wal')).existsSync(), isTrue);
      expect(File(p.join(unpacked.path, 'vault_meta.json')).existsSync(), isTrue);
      expect(File(p.join(unpacked.path, 'blobs', 'blob-a.enc')).existsSync(), isTrue);
      expect(File(p.join(unpacked.path, 'blobs', 'blob-b.enc')).existsSync(), isTrue);
      expect(File(p.join(unpacked.path, 'blobs', 'not-a-blob.txt')).existsSync(), isFalse, reason: 'only .enc blobs are backed up');
      final manifest = (jsonDecode(File(p.join(unpacked.path, 'backup_manifest.json')).readAsStringSync()) as Map).cast<String, dynamic>();
      expect(manifest['format'], 2);
      expect(manifest['vault_id'], 'vault-b1');
      expect(manifest['documents'], 7);
      expect(manifest['blobs'], 2);
      final sums = (manifest['files_sha256'] as Map).cast<String, dynamic>();
      expect(sums.keys.toSet(), containsAll(['vault_meta.json', 'vault.db', 'vault.db-wal', 'blobs/blob-a.enc', 'blobs/blob-b.enc']));
      expect(sums.containsKey('backup_manifest.json'), isFalse);
      for (final entry in sums.entries) {
        final actual = crypto.computeSha256(File(p.join(unpacked.path, entry.key)).readAsBytesSync());
        expect(actual, entry.value, reason: 'checksum for ${entry.key}');
      }

      // Restore over an existing vault moves the old one aside instead of deleting.
      final targetRoot = Directory(p.join(root.path, 'restore_target'));
      final target = Directory(p.join(targetRoot.path, 'vault'))..createSync(recursive: true);
      File(p.join(target.path, 'vault_meta.json')).writeAsStringSync('{"old":true}');
      File(p.join(target.path, 'old_marker.txt')).writeAsStringSync('keep me');
      // Device-local state must survive a full backup restore.
      File(p.join(target.path, 'device.json')).writeAsStringSync('{"id":"dev-local"}');
      File(p.join(target.path, 'private_workspaces.json')).writeAsStringSync('{"pin":"x"}');
      File(p.join(target.path, 'transport_state.json')).writeAsStringSync('{"folders":{}}');
      Directory(p.join(target.path, 'lan_tls')).createSync();
      File(p.join(target.path, 'lan_tls', 'cert.pem')).writeAsStringSync('CERT-LOCAL');
      Directory(p.join(target.path, 'backups')).createSync();
      File(p.join(target.path, 'backups', 'old.drbackup')).writeAsBytesSync([1, 2, 3]);
      final result = await svc.restoreBackup(backup: backup, dek: dek, vaultDir: target);
      expect(result.vaultId, 'vault-b1');
      expect(result.documentsInBackup, 7);
      expect(result.previousVaultMovedTo, isNotNull);
      final moved = Directory(result.previousVaultMovedTo!);
      expect(File(p.join(moved.path, 'old_marker.txt')).readAsStringSync(), 'keep me');
      expect(File(p.join(target.path, 'old_marker.txt')).existsSync(), isFalse);
      expect(File(p.join(target.path, 'vault.db')).readAsBytesSync(), List<int>.generate(300, (i) => i & 0xff));
      expect(jsonDecode(File(p.join(target.path, 'vault_meta.json')).readAsStringSync())['vault_id'], 'vault-b1');
      expect(File(p.join(target.path, 'backup_manifest.json')).existsSync(), isTrue, reason: 'unpacked tree is copied as-is');
      expect(File(p.join(target.path, 'blobs', 'blob-a.enc')).readAsStringSync(), 'cipher-a-marker');
      expect(File(p.join(target.path, 'device.json')).readAsStringSync(), '{"id":"dev-local"}');
      expect(File(p.join(target.path, 'private_workspaces.json')).readAsStringSync(), '{"pin":"x"}');
      expect(File(p.join(target.path, 'transport_state.json')).existsSync(), isTrue);
      expect(File(p.join(target.path, 'lan_tls', 'cert.pem')).readAsStringSync(), 'CERT-LOCAL');
      expect(File(p.join(target.path, 'backups', 'old.drbackup')).readAsBytesSync(), [1, 2, 3]);
    });

    test('unpack rejects a backup whose manifest checksum or file list does not match', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_craft_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final metaBytes = utf8.encode('{"vault_id":"vault-crafted"}');
      final dbBytes = utf8.encode('database-bytes');
      final blobBytes = utf8.encode('blob-bytes');

      Future<File> craft({required Map<String, String> sums, Map<String, List<int>> extraFiles = const {}}) {
        final files = <String, List<int>>{
          'vault_meta.json': metaBytes,
          'vault.db': dbBytes,
          'blobs/a.enc': blobBytes,
          'backup_manifest.json': utf8.encode(jsonEncode({'format': 2, 'vault_id': 'vault-crafted', 'documents': 1, 'files_sha256': sums})),
          ...extraFiles,
        };
        return _craftBackup(dir: dir, dek: dek, vaultId: 'vault-crafted', files: files);
      }

      final goodSums = {
        'vault_meta.json': crypto.computeSha256(metaBytes),
        'vault.db': crypto.computeSha256(dbBytes),
        'blobs/a.enc': crypto.computeSha256(blobBytes),
      };

      // Sanity: a correctly hashed crafted backup unpacks.
      final good = await craft(sums: goodSums);
      final unpacked = await svc.unpackBackup(backup: good, dek: dek, workDir: Directory(p.join(dir.path, 'good')));
      expect(File(p.join(unpacked.path, 'vault.db')).readAsBytesSync(), dbBytes);

      // Wrong checksum.
      final badSum = await craft(sums: {...goodSums, 'vault.db': '0' * 64});
      await expectLater(
        svc.unpackBackup(backup: badSum, dek: dek, workDir: Directory(p.join(dir.path, 'bad_sum'))),
        throwsA(predicate((e) => e is BackupException && e.message.contains('SHA-256'))),
      );

      // Missing file listed in manifest.
      final missing = await craft(sums: goodSums);
      // Remove blobs/a.enc from the zip by crafting without it.
      final archive = Archive()
        ..addFile(ArchiveFile('vault_meta.json', metaBytes.length, metaBytes))
        ..addFile(ArchiveFile('vault.db', dbBytes.length, dbBytes))
        ..addFile(ArchiveFile(
          'backup_manifest.json',
          utf8.encode(jsonEncode({'format': 2, 'documents': 1, 'files_sha256': goodSums})).length,
          utf8.encode(jsonEncode({'format': 2, 'documents': 1, 'files_sha256': goodSums})),
        ));
      final zipBytes = ZipEncoder().encodeBytes(archive);
      final payload = File(p.join(dir.path, 'missing_payload.zip'))..writeAsBytesSync(zipBytes);
      final enc = File(p.join(dir.path, 'missing_payload.enc'));
      final key = crypto.hkdf(dek, 'backup');
      await crypto.encryptFile(payload, enc, key, 'backup-vault-crafted');
      final meta = utf8.encode(jsonEncode({'vault_id': 'vault-crafted'}));
      final header = <int>[0x44, 0x52, 0x42, 0x4b, meta.length >> 24 & 0xff, meta.length >> 16 & 0xff, meta.length >> 8 & 0xff, meta.length & 0xff, ...meta];
      final out = File(p.join(dir.path, 'missing.drbackup'));
      final sink = out.openWrite();
      sink.add(header);
      await sink.addStream(enc.openRead());
      await sink.flush();
      await sink.close();
      expect(missing.existsSync(), isTrue);
      await expectLater(
        svc.unpackBackup(backup: out, dek: dek, workDir: Directory(p.join(dir.path, 'missing'))),
        throwsA(predicate((e) => e is BackupException && e.message.contains('неполная'))),
      );
    });

    test('local backup listing is newest-first and rotation keeps the newest N', () async {
      final vault = await makeVault('rotate');
      final root = vault.parent;
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final backups = Directory(p.join(vault.path, 'backups'))..createSync(recursive: true);
      for (final name in const ['docradar-20260101-010101.drbackup', 'docradar-20260303-030303.drbackup', 'docradar-20260202-020202.drbackup']) {
        File(p.join(backups.path, name)).writeAsStringSync('x');
      }
      File(p.join(backups.path, 'notes.txt')).writeAsStringSync('not a backup');

      final listed = svc.listLocalBackups(vault);
      expect(listed.map((b) => b.name).toList(), [
        'docradar-20260303-030303.drbackup',
        'docradar-20260202-020202.drbackup',
        'docradar-20260101-010101.drbackup',
      ]);
      expect(listed.first.sizeBytes, 1);

      expect(svc.rotateLocalBackups(vault, keep: 2), 1);
      expect(svc.listLocalBackups(vault).map((b) => b.name).toList(), [
        'docradar-20260303-030303.drbackup',
        'docradar-20260202-020202.drbackup',
      ]);
      expect(File(p.join(backups.path, 'notes.txt')).existsSync(), isTrue, reason: 'non-backup files are untouched');
      expect(svc.rotateLocalBackups(vault, keep: 0), 0, reason: 'keep < 1 is ignored');

      final outside = File(p.join(root.path, 'outside.txt'))..writeAsStringSync('outside');
      await svc.deleteLocalBackup(vault, '../outside.txt');
      expect(outside.existsSync(), isTrue, reason: 'basename prevents path traversal');
      await svc.deleteLocalBackup(vault, '../notes.txt');
      expect(File(p.join(backups.path, 'notes.txt')).existsSync(), isFalse, reason: 'resolves inside backups only');
      expect(outside.existsSync(), isTrue);
      await svc.deleteLocalBackup(vault, 'docradar-20260303-030303.drbackup');
      expect(svc.listLocalBackups(vault).map((b) => b.name).toList(), ['docradar-20260202-020202.drbackup']);
    });
  });

  group('PdfRenderService.thumbnailBytes', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('docradar_thumb_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    bool isJpeg(Uint8List bytes) => bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[bytes.length - 2] == 0xFF && bytes[bytes.length - 1] == 0xD9;

    test('image → JPEG preview <= 30 KB, downscaled to fit', () async {
      final image = img.Image(width: 500, height: 300);
      for (final px in image) {
        px.r = px.x % 256;
        px.g = px.y % 256;
        px.b = (px.x + px.y) % 256;
      }
      final file = File(p.join(dir.path, 'photo.png'))..writeAsBytesSync(img.encodePng(image));

      final thumb = await PdfRenderService.thumbnailBytes(file, mimeType: 'image/png', filename: 'photo.png');
      expect(thumb, isNotNull);
      expect(isJpeg(thumb!), isTrue);
      expect(thumb.length, lessThanOrEqualTo(PdfRenderService.maxThumbBytes));
      final decoded = img.decodeJpg(thumb);
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(360));
      expect(decoded.height, lessThanOrEqualTo(360));
      expect(decoded.width, greaterThan(decoded.height), reason: 'landscape aspect kept');

      // Small image is not upscaled.
      final small = img.Image(width: 80, height: 60);
      for (final px in small) {
        px.r = 120;
        px.g = 40;
        px.b = 200;
      }
      final smallFile = File(p.join(dir.path, 'small.png'))..writeAsBytesSync(img.encodePng(small));
      final smallThumb = await PdfRenderService.thumbnailBytes(smallFile, mimeType: 'image/png', filename: 'small.png');
      expect(smallThumb, isNotNull);
      final smallDecoded = img.decodeJpg(smallThumb!)!;
      expect(smallDecoded.width, 80);
      expect(smallDecoded.height, 60);
    });

    test('high-entropy image is shrunk iteratively until it fits the 30 KB budget', () async {
      final rnd = Random(42);
      final noisy = img.Image(width: 700, height: 700);
      for (final px in noisy) {
        px.r = rnd.nextInt(256);
        px.g = rnd.nextInt(256);
        px.b = rnd.nextInt(256);
      }
      final file = File(p.join(dir.path, 'noise.png'))..writeAsBytesSync(img.encodePng(noisy));
      final thumb = await PdfRenderService.thumbnailBytes(file, mimeType: 'image/png', filename: 'noise.png');
      expect(thumb, isNotNull, reason: 'downscale loop must reach the budget');
      expect(isJpeg(thumb!), isTrue);
      expect(thumb.length, lessThanOrEqualTo(PdfRenderService.maxThumbBytes));
      final decoded = img.decodeJpg(thumb)!;
      expect(decoded.width, lessThanOrEqualTo(360));
    });

    test('PDF first page renders to a JPEG preview <= 30 KB', () async {
      final doc = pw.Document();
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.all(24),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('SAMPLE DOCUMENT', style: const pw.TextStyle(fontSize: 28)),
              pw.SizedBox(height: 16),
              pw.Container(width: 300, height: 120, color: PdfColors.blue200),
            ],
          ),
        ),
      ));
      final pdfBytes = await doc.save();
      final file = File(p.join(dir.path, 'sample.pdf'))..writeAsBytesSync(pdfBytes);
      final thumb = await PdfRenderService.thumbnailBytes(file, mimeType: 'application/pdf', filename: 'sample.pdf');
      expect(thumb, isNotNull, reason: 'bundled pdfium renders the first page');
      expect(isJpeg(thumb!), isTrue);
      expect(thumb.length, lessThanOrEqualTo(PdfRenderService.maxThumbBytes));
      final decoded = img.decodeJpg(thumb)!;
      expect(decoded.width, greaterThan(50));
      expect(decoded.width, lessThanOrEqualTo(420));
    }, skip: Platform.isLinux ? 'pdfrx 2.4.8 pdfium native asset is not loadable in the headless Ubuntu test runner; target platforms are Windows and Android' : false);

    test('unsupported or undecodable files yield null', () async {
      final txt = File(p.join(dir.path, 'notes.txt'))..writeAsStringSync('plain text');
      expect(await PdfRenderService.thumbnailBytes(txt, mimeType: 'text/plain', filename: 'notes.txt'), isNull);
      final broken = File(p.join(dir.path, 'broken.png'))..writeAsBytesSync(utf8.encode('not an image'));
      expect(await PdfRenderService.thumbnailBytes(broken, mimeType: 'image/png', filename: 'broken.png'), isNull);
      final brokenPdf = File(p.join(dir.path, 'broken.pdf'))..writeAsBytesSync(utf8.encode('not a pdf'));
      expect(await PdfRenderService.thumbnailBytes(brokenPdf, mimeType: 'application/pdf', filename: 'broken.pdf'), isNull);
    });
  });

  group('XlsxExporter.buildMatrixWorkbook', () {
    test('writes Матрица + Сводка sheets with status cells, absent marker and shares', () {
      final bytes = XlsxExporter.buildMatrixWorkbook(
        rowLabels: const ['Иванов', 'Петров'],
        columnLabels: const ['Стандартный документ', 'Предписание'],
        cells: [
          [
            ReportMatrixCell(status: TrafficStatus.ok, dueDate: DateTime(2027, 1, 10), title: 'Паспорт', daysLeft: 300),
            null,
          ],
          [
            ReportMatrixCell(status: TrafficStatus.overdue, dueDate: DateTime(2026, 5, 1), title: 'Просрочено', daysLeft: -50),
            ReportMatrixCell(status: TrafficStatus.warning, dueDate: DateTime(2026, 6, 10), title: 'Скоро', daysLeft: 9),
          ],
        ],
        title: 'Матрица контроля',
        generatedAt: DateTime(2026, 6, 1),
      );
      expect(bytes.sublist(0, 2), [0x50, 0x4B]);
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toList();
      expect(names.where((n) => n.startsWith('xl/worksheets/sheet')).length, 2);
      String text(String name) => utf8.decode(archive.files.firstWhere((f) => f.name == name).content as List<int>);
      final shared = names.contains('xl/sharedStrings.xml') ? text('xl/sharedStrings.xml') : '';
      final matrix = text('xl/worksheets/sheet1.xml');
      final summary = text('xl/worksheets/sheet2.xml');
      final workbook = text('xl/workbook.xml');
      expect(workbook, contains('Матрица'));
      expect(workbook, contains('Сводка'));
      final combined = shared + matrix;
      expect(combined, contains('Иванов'));
      expect(combined, contains('Петров'));
      expect(combined, contains('Стандартный документ'));
      expect(combined, contains('Предписание'));
      expect(combined, contains('отсутствует'));
      expect(combined, contains('10.01.2027'));
      expect(combined, contains('01.05.2026'));
      expect(combined, contains('10.06.2026'));
      // The absent marker lives once in the shared-string table (referenced by the matrix cell and the summary row).
      expect(combined.split('отсутствует').length - 1, 1);
      final summaryText = shared + summary;
      expect(summaryText, contains('В норме'));
      expect(summaryText, contains('Просрочено'));
      expect(summaryText, contains('Скоро истекает'));
      expect(summaryText, contains('25.0%'), reason: 'each of 4 cells is 25%');
      expect(summaryText, contains('Матрица контроля'));
    });

    test('empty matrix still produces a readable workbook', () {
      final bytes = XlsxExporter.buildMatrixWorkbook(rowLabels: const [], columnLabels: const [], cells: const []);
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(archive.files.any((f) => f.name == 'xl/workbook.xml'), isTrue);
      expect(archive.files.where((f) => f.name.startsWith('xl/worksheets/sheet')).length, 2);
    });
  });
}
