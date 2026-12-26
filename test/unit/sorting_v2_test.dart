import 'dart:convert';

import 'package:docradar/core/archive/auto_router/ai_document_router.dart';
import 'package:docradar/core/archive/auto_router/auto_router_engine.dart';
import 'package:docradar/core/archive/auto_router/semantic_clustering_engine.dart';
import 'package:docradar/core/archive/auto_router/text_tokenizer.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/archive_repository.dart';
import 'package:docradar/features/archive/data/routing_repository.dart';
import 'package:docradar/features/archive/domain/folder_set.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/repo_harness.dart';

void main() {
  group('RU Snowball Stemmer & Folder-Hint Expansion', () {
    test('normalizes Russian inflected forms to a shared stem while keeping acronyms', () {
      final s1 = TextTokenizer.stem('договор');
      final s2 = TextTokenizer.stem('договора');
      final s3 = TextTokenizer.stem('договором');
      final s4 = TextTokenizer.stem('договоры');
      expect(s1, s2);
      expect(s1, s3);
      expect(s1, s4);

      expect(TextTokenizer.stem('пб'), 'пб');
      expect(TextTokenizer.stem('упд'), 'упд');
      expect(TextTokenizer.stem('апс'), 'апс');
      expect(TextTokenizer.stem('инн'), 'инн');
    });

    test('expandFolderHintTerms extracts leaf, parent, keyword and description weights', () {
      final hints = TextTokenizer.expandFolderHintTerms(
        'Бухгалтерия / Счета и оплаты',
        keywords: const ['ндс', 'упд'],
        description: 'Закрывающие документы поставщиков',
      );
      expect(hints, isNotEmpty);
      expect(hints.containsKey(TextTokenizer.stem('счета')), isTrue);
      expect(hints.containsKey('ндс'), isTrue);
      expect(hints.containsKey('упд'), isTrue);
      expect(
        hints['ндс']!,
        greaterThan(hints[TextTokenizer.stem('бухгалтерия')] ?? 0),
      );
    });
  });

  group('Custom FolderSet', () {
    test('parseLines and toLines round-trip paths, keywords and descriptions', () {
      const raw = '''
# комментарий
Бухгалтерия / Счета | ндс, упд | Входящие счета
Личное / Авто | осаго, стс
Просто папка
''';
      final entries = FolderSet.parseLines(raw);
      expect(entries.length, 3);
      expect(entries[0].normalizedPath, 'Бухгалтерия / Счета');
      expect(entries[0].keywords, ['ндс', 'упд']);
      expect(entries[0].description, 'Входящие счета');
      expect(entries[1].normalizedPath, 'Личное / Авто');
      expect(entries[2].normalizedPath, 'Просто папка');

      final set = FolderSet(id: 'fs1', name: 'Тест', entries: entries);
      final reparsed = FolderSet.parseLines(set.toLines());
      expect(reparsed.length, 3);
      expect(reparsed[0].keywords, ['ндс', 'упд']);
      expect(reparsed[0].description, 'Входящие счета');
    });

    test('saves, routes strictly against FolderSet, creates folders on apply, and Undoes cleanly', () async {
      final harness = await openTestRepo();
      addTearDown(() => harness.dispose());
      final archive = ArchiveRepository(repo: harness.repo);
      final routing = RoutingRepository(repo: harness.repo, archive: archive);
      final engine = AutoRouterEngine(archive: archive, routing: routing);

      final doc1 = await harness.repo.createDocument(
        const DocumentDraft(
          title: 'Полис ОСАГО на автомобиль',
          docType: 'standard',
        ),
      );
      final doc2 = await harness.repo.createDocument(
        const DocumentDraft(
          title: 'Счёт на оплату с НДС и УПД',
          docType: 'standard',
        ),
      );

      final set = await routing.saveFolderSet(
        name: 'Мой сет',
        entries: FolderSet.parseLines(
          'Автомобиль / Страховка | осаго, каско | Полисы на машину\n'
          'Финансы / Счета | счет, ндс, упд | Бухгалтерские счета',
        ),
      );
      final loadedSets = await routing.folderSets();
      expect(loadedSets.length, 1);
      expect(loadedSets.first.id, set.id);

      final decisions = await engine.previewBatchSort(
        [doc1.id, doc2.id],
        folderSet: set,
      );
      expect(decisions.length, 2);
      expect(
        decisions.firstWhere((d) => d.documentId == doc1.id).resolvedPath,
        'Автомобиль / Страховка',
      );
      expect(
        decisions.firstWhere((d) => d.documentId == doc2.id).resolvedPath,
        'Финансы / Счета',
      );

      final batchId = await engine.applyBatchSort(decisions);
      expect(batchId, isNotNull);
      final moved1 = await harness.repo.loadView(doc1.id);
      final moved2 = await harness.repo.loadView(doc2.id);
      expect(moved1!.doc.folderId, isNotNull);
      expect(moved2!.doc.folderId, isNotNull);
      expect(moved1.doc.folderId, isNot(moved2.doc.folderId));

      // Undo restores both documents to unfiled.
      await engine.undoBatchSort(batchId!);
      final undone1 = await harness.repo.loadView(doc1.id);
      final undone2 = await harness.repo.loadView(doc2.id);
      expect(undone1!.doc.folderId, isNull);
      expect(undone2!.doc.folderId, isNull);

      // Snapshot archive as FolderSet works.
      await archive.createFolder(name: 'Договоры');
      final snap = await routing.createFolderSetFromArchive(name: 'Снимок');
      expect(snap.entries.any((e) => e.normalizedPath == 'Договоры'), isTrue);

      // Rebuild classifier from archive preserves manual weights and learns filed docs.
      final f = (await archive.allFolders()).first;
      await harness.repo.patchDocument(doc1.id, (await harness.repo.loadView(doc1.id))!.doc.toCompanion(false));
      await archive.moveDocumentToFolder(doc1.id, f.id);
      final stats = await routing.rebuildClassifierFromArchive();
      expect(stats.documents, greaterThanOrEqualTo(1));
      expect(stats.folders, greaterThanOrEqualTo(1));
      expect(stats.terms, greaterThan(0));
    });
  });

  group('SemanticClusteringEngine & AI LRU cache', () {
    test('offline clustering separates distinct topics cleanly and buckets singletons', () {
      const engine = SemanticClusteringEngine();
      final docs = [
        const SemanticClusterDoc(
          documentId: '1',
          title: 'Акт проверки АПС и СОУЭ',
          issuer: 'МЧС России',
          ocrText: 'пожарная сигнализация обслуживание',
        ),
        const SemanticClusterDoc(
          documentId: '2',
          title: 'Предписание МЧС по пожарной безопасности',
          issuer: 'МЧС России',
          ocrText: 'устранение нарушений пожарной сигнализации АПС',
        ),
        const SemanticClusterDoc(
          documentId: '3',
          title: 'Счёт на оплату аренды НДС',
          issuer: 'ООО Альфа',
          ocrText: 'счет фактура УПД бухгалтерия',
        ),
        const SemanticClusterDoc(
          documentId: '4',
          title: 'Счёт и УПД за январь НДС',
          issuer: 'ООО Альфа',
          ocrText: 'счет оплата бухгалтерия УПД',
        ),
        const SemanticClusterDoc(
          documentId: '5',
          title: 'Уникальная личная заметка про отпуск в горах',
          ocrText: 'билеты отель маршрут',
        ),
      ];
      final clusters = engine.clusterOffline(
        docs,
        granularity: ClusterGranularity.balanced,
      );
      expect(clusters.length, greaterThanOrEqualTo(2));
      final fire = clusters.firstWhere((c) => c.documentIds.contains('1'));
      expect(fire.documentIds, contains('2'));
      expect(fire.documentIds, isNot(contains('3')));
      final acc = clusters.firstWhere((c) => c.documentIds.contains('3'));
      expect(acc.documentIds, contains('4'));
    });

    test('AI semantic grouping parses valid JSON and falls back cleanly on error', () async {
      var calls = 0;
      final okRouter = AiDocumentRouter(
        httpPost: (_, _, _, _) async {
          calls++;
          return (
            status: 200,
            body: jsonEncode({
              'message': {
                'content': jsonEncode({
                  'clusters': [
                    {
                      'folder_path': 'Безопасность / МЧС',
                      'reason': 'Документы по пожарной безопасности',
                      'document_ids': ['1', '2'],
                    },
                    {
                      'folder_path': 'Финансы / Счета',
                      'reason': 'Бухгалтерские документы',
                      'document_ids': ['3', '999'],
                    },
                  ],
                }),
              },
            }),
          );
        },
      );
      const engine = SemanticClusteringEngine();
      final docs = [
        const SemanticClusterDoc(documentId: '1', title: 'Акт МЧС'),
        const SemanticClusterDoc(documentId: '2', title: 'Предписание МЧС'),
        const SemanticClusterDoc(documentId: '3', title: 'Счёт НДС'),
      ];
      final aiClusters = await engine.groupDocuments(
        docs,
        aiRouter: okRouter,
        aiConfig: const AiRoutingConfig(
          mode: 'local',
          localPreset: 'ollama',
          baseUrl: 'http://127.0.0.1:11434',
          model: 'qwen2.5:7b',
        ),
      );
      expect(calls, 1);
      expect(aiClusters.first.source, 'ai_local');
      expect(aiClusters.first.folderPath, 'Безопасность / МЧС');
      // Hallucinated id '999' must be stripped.
      expect(aiClusters.expand((c) => c.documentIds), isNot(contains('999')));

      // Error fallback returns offline clusters.
      final badRouter = AiDocumentRouter(
        httpPost: (_, _, _, _) async => (status: 500, body: 'err'),
      );
      final fallback = await engine.groupDocuments(
        docs,
        aiRouter: badRouter,
        aiConfig: const AiRoutingConfig(
          mode: 'local',
          localPreset: 'ollama',
          baseUrl: 'http://127.0.0.1:11434',
          model: 'qwen2.5:7b',
        ),
      );
      expect(fallback.first.source, 'offline_cluster');
    });

    test('AiDocumentRouter LRU cache deduplicates identical classify requests', () async {
      var calls = 0;
      final router = AiDocumentRouter(
        httpPost: (_, _, _, _) async {
          calls++;
          return (
            status: 200,
            body: jsonEncode({
              'message': {
                'content': jsonEncode({
                  'folder_id': 'f1',
                  'confidence': 0.85,
                  'reason': 'Пожарный акт',
                }),
              },
            }),
          );
        },
      );
      const cfg = AiRoutingConfig(
        mode: 'local',
        localPreset: 'ollama',
        baseUrl: 'http://127.0.0.1:11434',
        model: 'qwen2.5:7b',
      );
      final r1 = await router.classify(
        config: cfg,
        documentId: 'd1',
        title: 'Акт ПБ',
        issuer: 'МЧС',
        docType: 'standard',
        filename: 'act.pdf',
        ocrText: 'пожарная проверка',
        folders: const [AiFolderOption(id: 'f1', path: 'ПБ', description: 'МЧС')],
      );
      final r2 = await router.classify(
        config: cfg,
        documentId: 'd1',
        title: 'Акт ПБ',
        issuer: 'МЧС',
        docType: 'standard',
        filename: 'act.pdf',
        ocrText: 'пожарная проверка',
        folders: const [AiFolderOption(id: 'f1', path: 'ПБ', description: 'МЧС')],
      );
      expect(r1?.targetFolderId, 'f1');
      expect(r2?.targetFolderId, 'f1');
      expect(calls, 1);
    });
  });
}
