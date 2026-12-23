import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/core/archive/auto_router/auto_router_engine.dart';
import 'package:docradar/core/archive/auto_router/local_classifier.dart';
import 'package:docradar/core/archive/auto_router/rules_evaluator.dart';
import 'package:docradar/core/archive/bulk_import_service.dart';
import 'package:docradar/core/utils/dr_date.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/archive_repository.dart';
import 'package:docradar/features/archive/data/routing_repository.dart';
import 'package:docradar/features/archive/domain/routing_decision.dart';
import 'package:docradar/services/ocr_service.dart';
import 'package:docradar/services/winrt_ocr_bridge.dart';
import 'package:docradar/ui/widgets/common.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../support/repo_harness.dart';
import '../support/widget_harness.dart';

Uint8List _png() {
  final im = img.Image(width: 80, height: 100);
  img.fill(im, color: img.ColorRgb8(240, 240, 240));
  return Uint8List.fromList(img.encodePng(im));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OCR terminal status persistence', () {
    Future<({AppController c, Directory root})> testContext(String name) async {
      final root = Directory.systemTemp.createTempSync('docradar_ocr_$name\_');
      addTearDown(() {
        try {
          if (root.existsSync()) root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final c = newTestController(root);
      await c.init();
      await c.createVault('Correct-Horse-9');
      c.acknowledgeRecoveryKey();
      addTearDown(() async {
        try {
          if (c.isUnlocked) await c.lock();
        } catch (_) {}
        c.dispose();
      });
      return (c: c, root: root);
    }

    test(
      'empty/failed OCR result is saved instead of staying pending',
      () async {
        if (Platform.isWindows) {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
        }
        final ctx = await testContext('empty');
        final c = ctx.c;
        final fakeBridge = WindowsOcrBridge(
          runProcess: (exe, args, env) async {
            File(env['DOCRADAR_OCR_OUT']!).writeAsStringSync('', flush: true);
            return ProcessResult(0, 0, '', '');
          },
        );
        c.ocr = OcrService(
          tempDirProvider: () async => c.vault.tempDir,
          tessDataDirProvider: () async => c.appDir,
          winOcrBridge: Platform.isWindows ? fakeBridge : null,
        );
        final doc = await c.repo.createDocument(
          const DocumentDraft(title: 'Empty OCR', isInbox: true),
        );
        final att = (await c.repo.addAttachmentBytes(
          doc.id,
          _png(),
          filename: 'blank.png',
        )).attachment!;
        await c.refresh();
        expect(c.pendingOcrAttachments.any((a) => a.id == att.id), isTrue);

        final job = await c.runOcrForAttachment(att.id);
        expect(job, isNotNull);
        expect(job!.outcome.text.trim(), isEmpty);
        expect(job.outcome.status, isNot(OcrStatus.done));
        final updated = (await c.repo.loadView(doc.id))!.attachments
            .firstWhere((a) => a.id == att.id);
        expect(updated.ocrStatus, job.outcome.dbStatus);
        expect(updated.ocrStatus, isNot('pending'));
        await c.refresh();
        expect(c.pendingOcrAttachments.any((a) => a.id == att.id), isFalse);
        expect(c.ocrRunningIds, isEmpty);
      },
    );

    test(
      'exception during OCR marks attachment failed and preserves old text',
      () async {
        final ctx = await testContext('error');
        final c = ctx.c;
        final doc = await c.repo.createDocument(
          const DocumentDraft(title: 'Broken blob', isInbox: true),
        );
        final att = (await c.repo.addAttachmentBytes(
          doc.id,
          _png(),
          filename: 'broken.png',
        )).attachment!;
        await c.repo.updateAttachmentOcr(
          att.id,
          ocrText: 'Старый сохранённый текст',
          qualityScore: 70,
          status: 'done',
        );
        // Remove the encrypted blob so decryptToTemp throws inside OCR.
        final blob = c.repo.blobs.blobFile(att.blobUuid);
        if (blob.existsSync()) blob.deleteSync();
        await c.refresh();
        final job = await c.runOcrForAttachment(att.id);
        expect(job, isNull);
        final updated = (await c.repo.loadView(doc.id))!.attachments
            .firstWhere((a) => a.id == att.id);
        expect(updated.ocrStatus, 'failed');
        expect(await c.repo.readOcrText(updated), 'Старый сохранённый текст');
        await c.refresh();
        expect(updated.ocrStatus, isNot('pending'));
      },
    );
  });

  group('AutoRouter action-only rules and feedback guards', () {
    test(
      'rule without folder applies actions and returns a real batch id',
      () async {
        final t = await openTestRepo(name: 'quality_route_actions');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = RoutingRepository(repo: t.repo, archive: arch);
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        await routing.saveRule(
          name: 'Метка ФСБ',
          priority: 10,
          conditions: {
            'op': 'OR',
            'rules': [
              {'field': 'issuer', 'operator': 'contains', 'value': 'ФСБ'},
            ],
          },
          actions: {
            'tags': ['ФСБ', '#Проверка'],
            'category': 'Проверки',
          },
        );
        final doc = await t.repo.createDocument(
          const DocumentDraft(
            title: 'Письмо',
            issuer: 'УФСБ России',
            isInbox: true,
          ),
        );
        final decision = await engine.classifyDocument(doc.id);
        expect(decision, isNotNull);
        expect(decision!.targetFolderId, isNull);
        expect(decision.resolvedPath, isEmpty);
        expect(decision.source, 'rule');
        expect(decision.confidence, 1.0);

        final batchId = await engine.applyBatchSort(
          [decision],
          learn: false,
          confirmed: false,
        );
        expect(batchId, isNotNull);
        final view = (await t.repo.loadView(doc.id))!;
        expect(view.doc.folderId, isNull);
        expect(view.doc.category, 'Проверки');
        expect(view.tags.map((e) => e.name), containsAll(['ФСБ', 'Проверка']));
        expect(view.doc.routingConfirmed, 0);
        expect(engine.lastAutoBatchId, isNull, reason: 'manual apply');

        // Undo reverses action-only fields too (category, tags, routing flags).
        await engine.undoBatchSort(batchId!);
        final reverted = (await t.repo.loadView(doc.id))!;
        expect(reverted.doc.folderId, isNull);
        expect(reverted.doc.category, isNull);
        expect(reverted.tags, isEmpty);
        expect(reverted.doc.routingConfirmed, 1);
        expect(reverted.doc.routingConfidence, isNull);
        expect(reverted.doc.autoRoutedRuleId, isNull);

        // Empty batches return null instead of a phantom batch id.
        expect(await engine.applyBatchSort(const []), isNull);
        final noop = RoutingDecision(
          documentId: doc.id,
          targetFolderId: null,
          resolvedPath: '',
          confidence: 1.0,
          source: 'manual',
          reason: 'no actions',
        );
        expect(await engine.applyBatchSort([noop], learn: false), isNull);
        expect(
          await engine.applyBatchSort([
            RoutingDecision(
              documentId: 'missing-doc-id',
              targetFolderId: null,
              resolvedPath: '',
              confidence: 1.0,
              source: 'manual',
              reason: 'missing',
            ),
          ]),
          isNull,
        );
      },
    );

    test(
      'dismissRoutingSuggestion clears stored suggestion and confirms card',
      () async {
        final t = await openTestRepo(name: 'quality_route_dismiss');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = RoutingRepository(repo: t.repo, archive: arch);
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        final folder = await arch.createFolder(name: 'Проверки');
        await routing.saveRule(
          name: 'Осторожное правило',
          priority: 10,
          conditions: {
            'op': 'OR',
            'rules': [
              {'field': 'issuer', 'operator': 'contains', 'value': 'ФСБ'},
            ],
          },
          targetFolderId: folder.id,
          minConfidence: 0.6,
        );
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Письмо', issuer: 'УФСБ России'),
        );
        await engine.autoRouteDocument(doc.id);
        final suggested = (await t.repo.loadView(doc.id))!;
        final custom = jsonDecode(suggested.doc.customFieldsJson) as Map;
        expect(custom['routing_suggestion_folder_id'], folder.id);
        expect(suggested.doc.folderId, isNull);
        expect(suggested.doc.routingConfirmed, 0);

        await engine.dismissRoutingSuggestion(doc.id);
        final dismissed = (await t.repo.loadView(doc.id))!;
        final custom2 = jsonDecode(dismissed.doc.customFieldsJson) as Map;
        expect(custom2.containsKey('routing_suggestion_path'), isFalse);
        expect(custom2.containsKey('routing_suggestion_folder_id'), isFalse);
        expect(custom2.containsKey('routing_suggestion_rule_id'), isFalse);
        expect(dismissed.doc.folderId, isNull);
        expect(dismissed.doc.routingConfirmed, 1);
      },
    );

    test('accept suggestion applies stored auto actions and tags', () async {
      final t = await openTestRepo(name: 'quality_accept_actions');
      addTearDown(t.dispose);
      final arch = ArchiveRepository(repo: t.repo);
      final routing = RoutingRepository(repo: t.repo, archive: arch);
      final engine = AutoRouterEngine(archive: arch, routing: routing);
      final folder = await arch.createFolder(name: 'Проверки');
      await routing.saveRule(
        name: 'Осторожное с действиями',
        priority: 10,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': 'issuer', 'operator': 'contains', 'value': 'ФСБ'},
          ],
        },
        targetFolderId: folder.id,
        actions: {
          'category': 'Проверки',
          'tags': ['ФСБ'],
          'buffer_days': [20, 5],
          'retention_years': 3,
        },
        minConfidence: 0.6,
      );
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Письмо', issuer: 'УФСБ России'),
      );
      await engine.autoRouteDocument(doc.id);
      final suggested = (await t.repo.loadView(doc.id))!;
      expect(suggested.doc.folderId, isNull);
      expect(suggested.doc.routingConfirmed, 0);
      final custom = jsonDecode(suggested.doc.customFieldsJson) as Map;
      expect(
        jsonDecode(custom['routing_suggestion_actions_json'] as String),
        isA<Map>(),
      );

      await engine.recordUserFeedback(
        documentId: doc.id,
        chosenFolderId: folder.id,
      );
      final accepted = (await t.repo.loadView(doc.id))!;
      expect(accepted.doc.folderId, folder.id);
      expect(accepted.doc.category, 'Проверки');
      expect(accepted.tags.map((e) => e.name), contains('ФСБ'));
      expect(accepted.doc.bufferDaysJson, contains('20'));
      expect(accepted.doc.retentionUntil, isNotNull);
      expect(accepted.doc.routingConfirmed, 1);
      final custom2 = jsonDecode(accepted.doc.customFieldsJson) as Map;
      expect(
        custom2.keys.any((k) => '$k'.startsWith('routing_suggestion_')),
        isFalse,
      );
    });

    test(
      'action-only suggestion is stored, accepted without moving and applied',
      () async {
        final t = await openTestRepo(name: 'quality_action_only_suggest');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = RoutingRepository(repo: t.repo, archive: arch);
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        await routing.saveRule(
          name: 'Только действия',
          priority: 10,
          conditions: {
            'op': 'OR',
            'rules': [
              {'field': 'issuer', 'operator': 'contains', 'value': 'МЧС'},
            ],
          },
          actions: {
            'category': 'Пожарная безопасность',
            'tags': ['МЧС'],
          },
          minConfidence: 0.6,
        );
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Письмо', issuer: 'МЧС России'),
        );
        await engine.autoRouteDocument(doc.id);
        final suggested = (await t.repo.loadView(doc.id))!;
        final custom = jsonDecode(suggested.doc.customFieldsJson) as Map;
        expect(custom['routing_suggestion_action_only'], isTrue);
        expect(suggested.doc.folderId, isNull);
        expect(suggested.doc.routingConfirmed, 0);

        await engine.recordUserFeedback(
          documentId: doc.id,
          chosenFolderId: null,
        );
        final accepted = (await t.repo.loadView(doc.id))!;
        expect(accepted.doc.folderId, isNull);
        expect(accepted.doc.category, 'Пожарная безопасность');
        expect(accepted.tags.map((e) => e.name), contains('МЧС'));
        expect(accepted.doc.routingConfirmed, 1);
      },
    );

    test('classifier phrase fallback only applies to 3+ word terms', () {
      const classifier = LocalClassifier();
      final two = classifier.best(
        docTermCounts: const {'пожарн': 2, 'безопасн': 2},
        terms: const [
          ClassifierTerm(
            folderId: 'f1',
            term: 'пожарн безопасн',
            manualWeight: 5,
          ),
        ],
      );
      expect(two, isNull, reason: 'two-word term must not match split tokens');
      final three = classifier.best(
        docTermCounts: const {'пожарн': 2, 'безопасн': 2, 'объект': 1},
        terms: const [
          ClassifierTerm(
            folderId: 'f2',
            term: 'пожарн безопасн объект',
            manualWeight: 5,
          ),
        ],
      );
      expect(three, isNotNull);
      expect(three!.folderId, 'f2');
    });

    test('evaluator supports overdue shorthand and boolean word aliases', () {
      const evaluator = RulesEvaluator();
      final now = DateTime(2026, 3, 10);
      final overdueRule = RoutingRuleSpec(
        id: 'r1',
        workspaceId: '',
        name: 'Просрочено',
        priority: 1,
        isEnabled: true,
        conditions: {'field': 'due_date', 'overdue': true},
        actions: const {},
      );
      final input = RuleDocumentInput(
        documentId: 'd1',
        title: 'Документ',
        dueDate: DateTime(2026, 3, 1),
        isArchived: true,
        now: now,
      );
      expect(evaluator.evaluate([overdueRule], input), isNotNull);
      final boolRule = RoutingRuleSpec(
        id: 'r2',
        workspaceId: '',
        name: 'В архиве',
        priority: 1,
        isEnabled: true,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': 'is_archived', 'operator': 'equals', 'value': 'да'},
          ],
        },
        actions: const {},
      );
      expect(evaluator.evaluate([boolRule], input), isNotNull);
      final notOverdue = RuleDocumentInput(
        documentId: 'd2',
        title: 'Документ',
        dueDate: DateTime(2026, 3, 20),
        now: now,
      );
      expect(evaluator.evaluate([overdueRule], notOverdue), isNull);
    });

    test(
      'recordUserFeedback refuses foreign workspace before learning',
      () async {
        final t = await openTestRepo(name: 'quality_route_ws');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = RoutingRepository(repo: t.repo, archive: arch);
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Документ', issuer: 'МЧС России'),
        );
        final otherWs = await t.repo.createWorkspace('Другое пространство');
        final foreign = await arch.createFolder(
          name: 'Чужая папка',
          workspaceId: otherWs.id,
        );
        await expectLater(
          engine.recordUserFeedback(
            documentId: doc.id,
            chosenFolderId: foreign.id,
          ),
          throwsA(isA<ArchiveException>()),
        );
        final after = (await t.repo.loadView(doc.id))!;
        expect(after.doc.folderId, isNull);
        expect(after.doc.routingConfirmed, 1);
        expect(await routing.terms(folderIds: {foreign.id}), isEmpty);
      },
    );
  });

  group('Card deadline and draft helpers', () {
    test(
      'workday deadlines derive dueDate from issue date and count on save',
      () async {
        final t = await openTestRepo(name: 'quality_workdays');
        addTearDown(t.dispose);
        final issue = DateTime(2026, 3, 2); // Monday
        final doc = await t.repo.createDocument(
          DocumentDraft(
            title: 'Приказ',
            issueDate: issue,
            deadlineMode: 'workdays',
            workdaysCount: 5,
          ),
        );
        final expected = t.repo.computeDueDate(
          issue,
          mode: 'workdays',
          workdaysCount: 5,
        )!;
        expect(msToDate(doc.doc.dueDate), expected);
        expect(msToDate(doc.doc.dueDate), DateTime(2026, 3, 9));

        final updated = await t.repo.updateDocument(
          doc.id,
          t.repo
              .draftFromView(doc)
              .copyWith(
                issueDate: DateTime(2026, 3, 6), // Friday
                clearDueDate: true,
              ),
        );
        final expected2 = t.repo.computeDueDate(
          DateTime(2026, 3, 6),
          mode: 'workdays',
          workdaysCount: 5,
        )!;
        expect(msToDate(updated.doc.dueDate), expected2);

        final explicit = await t.repo.createDocument(
          DocumentDraft(
            title: 'Явный срок',
            issueDate: issue,
            dueDate: DateTime(2026, 3, 10),
            deadlineMode: 'workdays',
            workdaysCount: 5,
          ),
        );
        expect(msToDate(explicit.doc.dueDate), DateTime(2026, 3, 10));
      },
    );

    test('DocumentDraft.copyWith updates dates, issuer and currency', () {
      final draft = DocumentDraft(
        title: 'Старый',
        issuer: 'Орган',
        issueDate: DateTime(2026, 1, 1),
        dueDate: DateTime(2026, 2, 2),
      );
      final changed = draft.copyWith(
        title: 'Новый',
        docNumber: '7',
        issuer: 'Новый орган',
        issueDate: DateTime(2026, 3, 3),
        dueDate: DateTime(2026, 4, 4),
        estimatedCost: 12.5,
        currency: 'USD',
      );
      expect(changed.title, 'Новый');
      expect(changed.docNumber, '7');
      expect(changed.issuer, 'Новый орган');
      expect(changed.issueDate, DateTime(2026, 3, 3));
      expect(changed.dueDate, DateTime(2026, 4, 4));
      expect(changed.estimatedCost, 12.5);
      expect(changed.currency, 'USD');
      final cleared = changed.copyWith(
        clearIssueDate: true,
        clearDueDate: true,
      );
      expect(cleared.issueDate, isNull);
      expect(cleared.dueDate, isNull);
    });

    test('regular file import runs AutoRouter after OCR', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_ocr_autoroute_',
      );
      addTearDown(() {
        try {
          if (root.existsSync()) root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final c = newTestController(root);
      await c.init();
      await c.createVault('Correct-Horse-9');
      c.acknowledgeRecoveryKey();
      addTearDown(() async {
        try {
          if (c.isUnlocked) await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final folder = await c.archiveRepo.createFolder(name: 'Приказы');
      await c.routingRepo.saveRule(
        name: 'Приказ',
        workspaceId: folder.workspaceId,
        priority: 10,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': 'ocr_text', 'operator': 'contains', 'value': 'приказ'},
          ],
        },
        targetFolderId: folder.id,
      );
      final src = File('${root.path}${Platform.pathSeparator}order.txt');
      src.writeAsStringSync(
        'ПРИКАЗ № 5 от 01.03.2026 о назначении ответственного',
        flush: true,
      );
      final results = await c.importFiles([src], toInbox: true);
      expect(results, hasLength(1));
      expect(results.single.status, 'imported');
      final docId = results.single.documentId!;
      final view = (await c.repo.loadView(docId))!;
      expect(view.doc.folderId, folder.id);
      expect(view.doc.routingConfirmed, 0);
      expect(c.lastRoutingBatchId, isNotNull);
    });
  });

  group('Bulk import hygiene', () {
    test(
      'skips hidden folders/files and only stores non-empty folder path',
      () async {
        final t = await openTestRepo(name: 'quality_bulk_hidden');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final src = Directory(t.dir.path).createTempSync('bulk_src_');
        addTearDown(() {
          try {
            if (src.existsSync()) src.deleteSync(recursive: true);
          } catch (_) {}
        });
        File('${src.path}${Platform.pathSeparator}root.txt')
          ..writeAsStringSync('root visible', flush: true);
        final sub = Directory('${src.path}${Platform.pathSeparator}sub')
          ..createSync(recursive: true);
        File('${sub.path}${Platform.pathSeparator}child.txt')
          ..writeAsStringSync('child visible', flush: true);
        final hidden = Directory('${src.path}${Platform.pathSeparator}.git')
          ..createSync(recursive: true);
        File('${hidden.path}${Platform.pathSeparator}config')
          ..writeAsStringSync('hidden service', flush: true);
        final hiddenSub = Directory(
          '${sub.path}${Platform.pathSeparator}.hidden',
        )..createSync(recursive: true);
        File('${hiddenSub.path}${Platform.pathSeparator}secret.txt')
          ..writeAsStringSync('hidden nested', flush: true);

        final service = BulkImportService(repo: t.repo, archive: arch);
        final preview = await service.scanDirectoryAsync(src);
        expect(preview.fileCount, 2);
        expect(preview.folders, ['sub']);

        final state = await service.importDirectory(
          src,
          options: const BulkImportOptions(
            preserveStructure: true,
            toArchive: true,
            queueOcr: false,
          ),
        );
        expect(state.importedFiles, 2);
        expect(state.failedFiles, 0);
        expect(state.createdFolders, 1);
        final views = await t.repo.loadAllViews();
        final rootDoc = views.firstWhere(
          (v) => v.title.toLowerCase() == 'root',
        );
        final childDoc = views.firstWhere(
          (v) => v.title.toLowerCase() == 'child',
        );
        final rootCustom = jsonDecode(rootDoc.doc.customFieldsJson) as Map;
        final childCustom = jsonDecode(childDoc.doc.customFieldsJson) as Map;
        expect(rootCustom['archive_folder_path'], isNull);
        expect(rootCustom['imported_relative_path'], 'root.txt');
        expect(childCustom['archive_folder_path'], 'sub');
        expect(childDoc.doc.folderId, isNotNull);
        expect(views.length, 2);
      },
    );
  });

  group('Currency display helpers', () {
    test('formats per-document currency and grouped totals', () {
      expect(formatMoneyFor(1250, 'USD'), r'1 250 $');
      expect(formatMoneyFor(500, 'EUR'), '500 €');
      expect(formatMoneyFor(100, 'RUB'), '100 ₽');
      expect(formatMoneyFor(100, null), '100 ₽');
      expect(formatMoneyFor(null, 'USD'), '—');
      expect(
        formatCurrencyTotals(const {'RUB': 1000, 'USD': 50}),
        r'1 000 ₽ + 50 $',
      );
      expect(formatCurrencyTotals(const {}), '—');
      expect(docTypeTitle('contract'), 'Договор / контракт');
    });
  });

  group('OCR text post-processing', () {
    test('rejoins hyphenated line breaks and cleans punctuation spacing', () {
      final normalized = OcrService.normalizeOcrText(
        '\uFEFFПриказ о назначении ответ-\nственного за пожарную безопас-\nность .\r\n'
        'Срок : до 15.04.2026 , сумма 1 234,50 руб .\f\f\f'
        'Москва-\nСити\n  отступ сохранён   ',
      );
      expect(normalized, contains('ответственного'));
      expect(normalized, contains('безопасность.'));
      expect(normalized, contains('Срок: до 15.04.2026, сумма 1 234,50 руб.'));
      // Capitalised hyphen compound is not treated as a word break.
      expect(normalized, contains('Москва-\nСити'));
      expect(normalized, contains('\n  отступ сохранён'));
      expect(normalized.split('\n').last.endsWith(' '), isFalse);
      expect(OcrService.normalizeOcrText('доку\u00ADмент'), 'документ');
      expect(OcrService.normalizeOcrText('   '), isEmpty);
    });
  });
}
