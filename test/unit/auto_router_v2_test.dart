import 'dart:typed_data';

import 'package:docradar/core/archive/auto_router/auto_router_engine.dart';
import 'package:docradar/core/archive/auto_router/rules_evaluator.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/archive_repository.dart';
import 'package:docradar/features/archive/data/routing_repository.dart';
import 'package:docradar/features/archive/domain/routing_decision.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/repo_harness.dart';

RuleDocumentInput _input({
  String title = 'Документ',
  String docNumber = '',
  String issuer = '',
  String ownerName = '',
  String category = '',
  String docType = 'standard',
  List<String> tags = const [],
  String ocrText = '',
  double? estimatedCost,
  String currency = 'RUB',
  int? ocrQuality,
  String ocrStatus = 'pending',
  bool isArchived = false,
  bool isInbox = false,
  DateTime? issueDate,
  DateTime? dueDate,
  DateTime? now,
}) => RuleDocumentInput(
  documentId: 'doc-1',
  title: title,
  docNumber: docNumber,
  issuer: issuer,
  ownerName: ownerName,
  category: category,
  docType: docType,
  tags: tags,
  ocrText: ocrText,
  estimatedCost: estimatedCost,
  currency: currency,
  ocrQuality: ocrQuality,
  ocrStatus: ocrStatus,
  isArchived: isArchived,
  isInbox: isInbox,
  issueDate: issueDate,
  dueDate: dueDate,
  now: now,
);

Map<String, dynamic> _cond(String field, String operator, [Object? value]) => {
  'field': field,
  'operator': operator,
  'value': ?value,
};

RoutingRuleSpec _rule({
  required Map<String, dynamic> conditions,
  Map<String, dynamic> actions = const {},
  String? targetPathTemplate,
  String? targetFolderId,
  double minConfidence = 0.8,
  int priority = 10,
}) => RoutingRuleSpec(
  id: 'rule-1',
  workspaceId: 'ws-1',
  name: 'Тест',
  priority: priority,
  isEnabled: true,
  conditions: conditions,
  targetPathTemplate: targetPathTemplate,
  targetFolderId: targetFolderId,
  actions: actions,
  minConfidence: minConfidence,
);

RuleEvaluation? _evaluate(
  RuleDocumentInput input,
  Map<String, dynamic> conditions, {
  Map<String, dynamic> actions = const {},
}) => const RulesEvaluator().evaluate([
  _rule(conditions: conditions, actions: actions),
], input);

bool _matches(RuleDocumentInput input, Map<String, dynamic> cond) =>
    _evaluate(input, cond) != null;

void main() {
  group('RulesEvaluator numeric operators', () {
    test('gt/gte/lt/lte work for estimated_cost, ocr_quality and commas', () {
      final input = _input(estimatedCost: 1500.5, ocrQuality: 85);
      expect(_matches(input, _cond('estimated_cost', 'gt', '1 000')), isTrue);
      expect(_matches(input, _cond('estimated_cost', 'gte', '1500,5')), isTrue);
      expect(_matches(input, _cond('estimated_cost', 'lt', '2000')), isTrue);
      expect(_matches(input, _cond('estimated_cost', 'lte', '1500,5')), isTrue);
      expect(
        _matches(input, _cond('estimated_cost', 'less', '1500,5')),
        isFalse,
      );
      expect(
        _matches(input, _cond('estimated_cost', 'greater_or_equal', '1500,5')),
        isTrue,
      );
      expect(_matches(input, _cond('amount', 'gt', '1000')), isTrue);
      expect(_matches(input, _cond('ocr_quality', 'gte', '85')), isTrue);
      expect(_matches(input, _cond('quality', 'less_or_equal', '84')), isFalse);
      expect(_matches(input, _cond('ocr_quality', 'lte', '85')), isTrue);
    });

    test('empty actual is false and nested AND/OR groups work', () {
      final empty = _input(estimatedCost: null, ocrQuality: null);
      expect(_matches(empty, _cond('estimated_cost', 'gt', '0')), isFalse);
      expect(_matches(empty, _cond('ocr_quality', 'lt', '100')), isFalse);
      expect(_matches(empty, _cond('estimated_cost', 'lte', '0')), isFalse);

      final input = _input(
        estimatedCost: 2500,
        currency: 'RUB',
        ocrQuality: 71,
      );
      final nested = <String, dynamic>{
        'op': 'AND',
        'rules': [
          {
            'op': 'OR',
            'rules': [
              _cond('estimated_cost', 'gt', '1000'),
              _cond('currency', 'equals', 'USD'),
            ],
          },
          _cond('ocr_quality', 'gte', '70'),
        ],
      };
      expect(_matches(input, nested), isTrue);

      final failing = <String, dynamic>{
        'op': 'AND',
        'rules': [
          {
            'op': 'OR',
            'rules': [
              _cond('estimated_cost', 'lt', '1000'),
              _cond('currency', 'equals', 'USD'),
            ],
          },
          _cond('ocr_quality', 'gte', '70'),
        ],
      };
      expect(_matches(input, failing), isFalse);
    });

    test('evidence in reason mentions the matched numeric field', () {
      final input = _input(estimatedCost: 5000);
      final evaluated = _evaluate(input, _cond('estimated_cost', 'gt', '1000'));
      expect(evaluated, isNotNull);
      expect(evaluated!.reason, contains('Правило «Тест»'));
      expect(evaluated.reason, contains('estimated_cost'));
    });
  });

  group('RulesEvaluator date operators', () {
    final now = DateTime(2026, 12, 23);

    test('before/after/on compare calendar days with ru/iso/text dates', () {
      final input = _input(
        issueDate: DateTime(2026, 11, 1),
        dueDate: DateTime(2026, 12, 25),
        now: now,
      );
      expect(
        _matches(input, _cond('issue_date', 'before', '01.12.2026')),
        isTrue,
      );
      expect(
        _matches(input, _cond('issue_date', 'until', '2026-11-01')),
        isFalse,
      );
      expect(
        _matches(input, _cond('issue_date', 'after', '2026-10-31')),
        isTrue,
      );
      expect(
        _matches(input, _cond('issue_date', 'since', '01/11/2026')),
        isFalse,
      );
      expect(
        _matches(input, _cond('issue_date', 'on', '1 ноября 2026')),
        isTrue,
      );
      expect(
        _matches(input, _cond('issue_date', 'date_equals', '2026-11-01')),
        isTrue,
      );
      expect(
        _matches(input, _cond('issue_date', 'before', 'not-a-date')),
        isFalse,
      );
    });

    test('within_days includes today and rejects zero/negative/empty', () {
      final input = _input(dueDate: DateTime(2026, 12, 25), now: now);
      expect(_matches(input, _cond('due_date', 'within_days', '3')), isTrue);
      expect(_matches(input, _cond('due_date', 'within_days', '2')), isTrue);
      expect(_matches(input, _cond('due_date', 'within_days', '1')), isFalse);
      expect(_matches(input, _cond('due_date', 'within_days', '0')), isFalse);
      expect(_matches(input, _cond('due_date', 'within_days', '-3')), isFalse);
      expect(_matches(input, _cond('due_date', 'within_days', '')), isFalse);
      expect(
        _matches(
          _input(dueDate: DateTime(2026, 12, 23), now: now),
          _cond('due_date', 'within_days', '1'),
        ),
        isTrue,
      );
      expect(
        _matches(
          _input(dueDate: DateTime(2026, 12, 20), now: now),
          _cond('due_date', 'within_days', '5'),
        ),
        isFalse,
      );
    });

    test('overdue and date empty/not_empty', () {
      expect(
        _matches(
          _input(dueDate: DateTime(2026, 12, 20), now: now),
          _cond('due_date', 'overdue'),
        ),
        isTrue,
      );
      expect(
        _matches(
          _input(dueDate: DateTime(2026, 12, 23), now: now),
          _cond('due_date', 'overdue'),
        ),
        isFalse,
      );
      expect(
        _matches(
          _input(dueDate: DateTime(2026, 12, 25), now: now),
          _cond('due_date', 'overdue'),
        ),
        isFalse,
      );
      expect(
        _matches(_input(dueDate: null, now: now), _cond('due_date', 'overdue')),
        isFalse,
      );
      expect(
        _matches(
          _input(dueDate: DateTime(2026, 12, 25), now: now),
          _cond('due_date', 'not_empty'),
        ),
        isTrue,
      );
      expect(
        _matches(
          _input(issueDate: null, now: now),
          _cond('issue_date', 'empty'),
        ),
        isTrue,
      );
      expect(
        _matches(
          _input(issueDate: DateTime(2026, 11, 1), now: now),
          _cond('issue_date', 'empty'),
        ),
        isFalse,
      );
    });
  });

  group('RulesEvaluator tag and list operators', () {
    final input = _input(
      tags: ['МЧС', 'Проверка'],
      issuer: 'ГУ МЧС России',
      ownerName: 'Иванов И.И.',
    );

    test('has_tag/not_has_tag ignore case and hash', () {
      expect(_matches(input, _cond('tags', 'has_tag', 'мчс')), isTrue);
      expect(_matches(input, _cond('tags', 'has_tag', '#Проверка')), isTrue);
      expect(
        _matches(input, _cond('tags', 'has_tag', ['Пожар', 'мчс'])),
        isTrue,
      );
      expect(_matches(input, _cond('tags', 'has_tag', 'ГО')), isFalse);
      expect(_matches(input, _cond('tags', 'has_tag', '')), isFalse);
      expect(_matches(input, _cond('tags', 'not_has_tag', 'ГО')), isTrue);
      expect(_matches(input, _cond('tags', 'not_has_tag', 'мчс')), isFalse);
    });

    test('in_list/not_in_list accept comma strings and lists with ё/е', () {
      expect(
        _matches(input, _cond('issuer', 'in_list', 'ФСБ, ГУ МЧС России')),
        isTrue,
      );
      expect(
        _matches(input, _cond('issuer', 'in_list', ['ФСБ', 'ГУ МЧС России'])),
        isTrue,
      );
      expect(_matches(input, _cond('issuer', 'in_list', 'ФСБ, МВД')), isFalse);
      expect(
        _matches(input, _cond('issuer', 'not_in_list', 'ФСБ, МВД')),
        isTrue,
      );
      expect(
        _matches(input, _cond('issuer', 'not_in_list', 'фсб, гу мчс россии')),
        isFalse,
      );
      expect(
        _matches(
          _input(issuer: 'ООО Василёк'),
          _cond('issuer', 'in_list', 'ООО Василек'),
        ),
        isTrue,
      );
      expect(
        _matches(input, _cond('owner_name', 'in_list', 'Петров, Сидоров')),
        isFalse,
      );
    });
  });

  group('RulesEvaluator new document fields', () {
    final input = RuleDocumentInput(
      documentId: 'doc-2',
      title: 'Договор поставки',
      docNumber: 'Д-42',
      issuer: 'ООО Ромашка',
      ownerName: 'Иванов И.И.',
      category: 'Договоры',
      estimatedCost: 4500,
      currency: 'RUB',
      ocrQuality: 88,
      ocrStatus: 'done',
      isArchived: true,
      isInbox: false,
      issueDate: DateTime(2026, 1, 15),
      dueDate: DateTime(2026, 2, 1),
      workspaceId: 'ws-1',
    );

    test('all new fields are available in conditions', () {
      final rule = _rule(
        conditions: {
          'op': 'AND',
          'rules': [
            _cond('owner_name', 'equals', 'Иванов И.И.'),
            _cond('category', 'contains', 'договор'),
            _cond('estimated_cost', 'gte', '4500'),
            _cond('currency', 'equals', 'RUB'),
            _cond('ocr_quality', 'gte', '80'),
            _cond('ocr_status', 'equals', 'done'),
            _cond('is_archived', 'equals', '1'),
            _cond('is_inbox', 'equals', '0'),
            _cond('issue_date', 'on', '15.01.2026'),
            _cond('due_date', 'not_empty'),
          ],
        },
      );
      final evaluated = const RulesEvaluator().evaluate([rule], input);
      expect(evaluated, isNotNull);
      expect(evaluated!.reason, contains('Правило «Тест»'));
    });

    test('field() exposes aliases and ISO dates', () {
      expect(input.field('owner_name'), 'Иванов И.И.');
      expect(input.field('owner'), 'Иванов И.И.');
      expect(input.field('category'), 'Договоры');
      expect(input.field('amount'), '4500');
      expect(input.field('currency'), 'RUB');
      expect(input.field('quality'), '88');
      expect(input.field('ocr_status'), 'done');
      expect(input.field('is_archived'), '1');
      expect(input.field('is_inbox'), '0');
      expect(input.field('issue_date'), '2026-01-15');
      expect(input.field('due_date'), '2026-02-01');
      expect(_input(estimatedCost: null).field('estimated_cost'), '');
      expect(_input(ocrQuality: null).field('ocr_quality'), '');
      expect(_input(issueDate: null).field('issue_date'), '');
    });
  });

  group('RulesEvaluator.templateSegments v2', () {
    test(
      'renders quarter/day/doc_type/category/doc_number with sanitizing',
      () {
        final input = _input(
          issueDate: DateTime(2026, 5, 7),
          docType: 'prescription',
          category: 'Пожарная безопасность',
          docNumber: '12-МЧС',
          issuer: 'МЧС',
          ownerName: '',
        );
        expect(
          RulesEvaluator.templateSegments(
            '{year}/{month}/{quarter}/{day}/{doc_type}/{category}/{doc_number}/{issuer}/{owner}',
            input,
          ),
          [
            '2026',
            '05',
            '2',
            '07',
            'prescription',
            'Пожарная безопасность',
            '12-МЧС',
            'МЧС',
            'Не указан',
          ],
        );
      },
    );

    test(
      'sanitizes slashes inside values, falls back to now, handles empty',
      () {
        expect(
          RulesEvaluator.templateSegments(
            '{category}',
            _input(category: 'A/B:C*D?'),
          ),
          ['A B C D'],
        );
        expect(
          RulesEvaluator.templateSegments(
            '{year}-{month}-{day}',
            _input(),
            now: DateTime(2026, 2, 3),
          ),
          ['2026-02-03'],
        );
        expect(
          RulesEvaluator.templateSegments(
            '{quarter}',
            _input(issueDate: DateTime(2026, 12, 1)),
          ),
          ['4'],
        );
        expect(
          RulesEvaluator.templateSegments(
            '{doc_type}/{category}/{doc_number}',
            _input(),
          ),
          ['standard', 'Не указан', 'Не указан'],
        );
        expect(
          RulesEvaluator.templateSegments(
            '  //  ',
            _input(issueDate: DateTime(2026, 5, 7)),
          ),
          ['Без названия'],
        );
      },
    );
  });

  group('AutoRouterEngine v2 integration', () {
    test(
      'uses new fields, applies category action and undo restores folder',
      () async {
        final t = await openTestRepo(name: 'auto_router_v2');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = RoutingRepository(repo: t.repo, archive: arch);
        final fixedNow = DateTime(2026, 12, 23);
        await routing.saveRule(
          name: 'Договоры от 1000',
          priority: 10,
          conditions: {
            'op': 'AND',
            'rules': [
              _cond('category', 'equals', 'Договоры'),
              _cond('estimated_cost', 'gte', '1 000'),
              _cond('owner_name', 'contains', 'Иванов'),
              _cond('currency', 'equals', 'RUB'),
              _cond('ocr_quality', 'gte', '80'),
              _cond('ocr_status', 'equals', 'done'),
              _cond('due_date', 'within_days', '5'),
              _cond('is_inbox', 'equals', '1'),
              _cond('is_archived', 'equals', '0'),
              _cond('tags', 'has_tag', 'Подписан'),
            ],
          },
          targetPathTemplate: '{year} / Q{quarter} / {day} / {doc_type} / {category} / {doc_number}',
          actions: {
            'category': 'Авто-договоры',
            'doc_type': 'contract',
            'tags': ['Авто'],
            'is_archived': true,
          },
        );
        final doc = await t.repo.createDocument(
          DocumentDraft(
            title: 'Договор поставки',
            docNumber: 'Д-42',
            issuer: 'ООО Ромашка',
            ownerName: 'Иванов И.И.',
            category: 'Договоры',
            estimatedCost: 2500,
            currency: 'RUB',
            issueDate: DateTime(2026, 12, 1),
            dueDate: DateTime(2026, 12, 26),
            isInbox: true,
            tags: const ['Подписан'],
          ),
        );
        final att1 = await t.repo.addAttachmentBytes(
          doc.id,
          Uint8List.fromList([1, 2, 3]),
          filename: 'scan1.txt',
          mimeType: 'text/plain',
        );
        await t.repo.updateAttachmentOcr(
          att1.attachment!.id,
          ocrText: 'Договор поставки',
          qualityScore: 65,
          status: 'done',
        );
        final att2 = await t.repo.addAttachmentBytes(
          doc.id,
          Uint8List.fromList([4, 5, 6]),
          filename: 'scan2.txt',
          mimeType: 'text/plain',
        );
        await t.repo.updateAttachmentOcr(
          att2.attachment!.id,
          ocrText: 'Спецификация',
          qualityScore: 92,
          status: 'done',
        );

        final engine = AutoRouterEngine(
          archive: arch,
          routing: routing,
          now: () => fixedNow,
        );
        final decision = await engine.classifyDocument(doc.id);
        expect(decision, isNotNull);
        expect(decision!.source, 'rule');
        expect(decision.confidence, 1.0);
        expect(
          decision.resolvedPath,
          '2026 / Q4 / 01 / standard / Договоры / Д-42',
        );

        final batchId = await engine.applyBatchSort([decision], learn: false);
        final moved = await t.repo.loadView(doc.id);
        expect(moved!.doc.category, 'Авто-договоры');
        expect(moved.doc.docType, 'contract');
        expect(moved.doc.folderId, isNotNull);
        expect(moved.isArchived, isTrue);
        expect(
          moved.tags.map((e) => e.name),
          containsAll(['Подписан', 'Авто']),
        );
        final folders = await arch.allFolders();
        final folderPath = _folderPath(folders, moved.doc.folderId);
        expect(folderPath, '2026 / Q4 / 01 / standard / Договоры / Д-42');

        expect(batchId, isNotNull);
        await engine.undoBatchSort(batchId!);
        final reverted = await t.repo.loadView(doc.id);
        expect(reverted!.doc.folderId, isNull);
        expect(reverted.doc.isArchived, 0);
      },
    );

    test(
      'pending OCR status and archived empty-attachment document match',
      () async {
        final t = await openTestRepo(name: 'auto_router_v2_pending');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        final routing = RoutingRepository(repo: t.repo, archive: arch);
        final folder = await arch.createFolder(name: 'Архивные');
        await routing.saveRule(
          name: 'Архив без OCR',
          priority: 10,
          conditions: {
            'op': 'AND',
            'rules': [
              _cond('is_archived', 'equals', '1'),
              _cond('ocr_status', 'equals', 'pending'),
              _cond('ocr_quality', 'empty'),
            ],
          },
          targetFolderId: folder.id,
        );
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Архивный документ', isArchived: true),
        );
        final engine = AutoRouterEngine(archive: arch, routing: routing);
        final decision = await engine.classifyDocument(doc.id);
        expect(decision, isNotNull);
        expect(decision!.source, 'rule');
        expect(decision.targetFolderId, folder.id);
      },
    );
  });
}

String? _folderPath(List<dynamic> folders, String? id) {
  if (id == null) return null;
  final byId = <String, dynamic>{for (final f in folders) f.id.toString(): f};
  final names = <String>[];
  dynamic current = byId[id];
  while (current != null) {
    names.insert(0, current.name.toString());
    final parent = current.parentId?.toString();
    current = parent == null ? null : byId[parent];
  }
  return names.join(' / ');
}
