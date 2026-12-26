import 'dart:convert';

import 'package:docradar/core/archive/auto_router/ai_document_router.dart';
import 'package:docradar/core/archive/auto_router/local_classifier.dart';
import 'package:docradar/core/archive/auto_router/text_tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiPiiRedactor', () {
    test('masks INN, SNILS, passport, account, phone and email', () {
      const sample =
          'ИНН 7707083893, СНИЛС 123-456-789 01, паспорт 45 10 123456, '
          'р/с 40702810400000012345, тел. +7 (999) 123-45-67, email user@example.ru';
      final masked = AiPiiRedactor.redact(sample);
      expect(masked, isNot(contains('7707083893')));
      expect(masked, isNot(contains('123-456-789 01')));
      expect(masked, isNot(contains('45 10 123456')));
      expect(masked, isNot(contains('40702810400000012345')));
      expect(masked, isNot(contains('123-45-67')));
      expect(masked, isNot(contains('user@example.ru')));
      expect(masked, contains('[СКРЫТО_ИНН]'));
      expect(masked, contains('[СКРЫТО_СНИЛС]'));
      expect(masked, contains('[СКРЫТО_ПАСПОРТ]'));
      expect(masked, contains('[СКРЫТО_СЧЁТ]'));
      expect(masked, contains('[СКРЫТО_ТЕЛ]'));
      expect(masked, contains('[СКРЫТО_EMAIL]'));
    });
  });

  group('AiDocumentRouter', () {
    test('enforces loopback/LAN only for local mode and HTTPS for custom_api', () {
      expect(
        AiDocumentRouter.validateEndpoint(
          const AiRoutingConfig(
            mode: 'local',
            baseUrl: 'http://127.0.0.1:11434',
          ),
        ),
        isNull,
      );
      expect(
        AiDocumentRouter.validateEndpoint(
          const AiRoutingConfig(
            mode: 'local',
            baseUrl: 'http://192.168.1.50:1234/v1',
          ),
        ),
        isNull,
      );
      expect(
        AiDocumentRouter.validateEndpoint(
          const AiRoutingConfig(
            mode: 'local',
            baseUrl: 'https://api.openai.com/v1',
          ),
        ),
        isNotNull,
      );
      expect(
        AiDocumentRouter.validateEndpoint(
          const AiRoutingConfig(
            mode: 'custom_api',
            baseUrl: 'http://api.example.com/v1',
          ),
        ),
        isNotNull,
      );
      expect(
        AiDocumentRouter.validateEndpoint(
          const AiRoutingConfig(
            mode: 'custom_api',
            baseUrl: 'https://api.example.com/v1',
          ),
        ),
        isNull,
      );
    });

    test('classifies via mocked Ollama /api/chat and redacts PII', () async {
      String? capturedBody;
      Uri? capturedUri;
      final router = AiDocumentRouter(
        httpGet: (uri, headers, timeout) async => (
          status: 200,
          body: jsonEncode({
            'models': [
              {'name': 'qwen2.5:7b'},
              {'name': 'gemma3:4b'},
            ],
          }),
        ),
        httpPost: (uri, headers, body, timeout) async {
          capturedUri = uri;
          capturedBody = body;
          return (
            status: 200,
            body: jsonEncode({
              'message': {
                'content': jsonEncode({
                  'folder_id': 'f-pb',
                  'confidence': 0.88,
                  'reason': 'Документ о пожарной сигнализации',
                  'tags': ['МЧС', 'АПС'],
                  'doc_type': 'prescription',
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
        redactPii: true,
      );
      final models = await router.listModels(cfg);
      expect(models, ['gemma3:4b', 'qwen2.5:7b']);

      final decision = await router.classify(
        config: cfg,
        documentId: 'doc-1',
        title: 'Акт обследования АПС',
        issuer: 'МЧС России',
        docType: 'standard',
        filename: 'act.pdf',
        ocrText: 'ИНН 7707083893 телефон +7 999 111-22-33 проверка АПС',
        folders: const [
          AiFolderOption(id: 'f-pb', path: 'Пожарная безопасность / АПС'),
          AiFolderOption(id: 'f-auto', path: 'Личное / Авто'),
        ],
      );
      expect(capturedUri?.path, '/api/chat');
      expect(capturedBody, isNot(contains('7707083893')));
      expect(capturedBody, contains('[СКРЫТО_ИНН]'));
      expect(decision, isNotNull);
      expect(decision!.targetFolderId, 'f-pb');
      expect(decision.source, 'ai_local');
      expect(decision.confidence, closeTo(0.88, 0.001));
      expect(decision.autoActions['tags'], ['МЧС', 'АПС']);
      expect(decision.autoActions['doc_type'], 'prescription');
    });

    test('classifies via mocked OpenAI-compatible custom_api and rejects hallucinated folder_id', () async {
      var authHeader = '';
      var replyId = 'f-contract';
      final router = AiDocumentRouter(
        httpPost: (uri, headers, body, timeout) async {
          authHeader = headers['authorization'] ?? '';
          return (
            status: 200,
            body: jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'folder_id': replyId,
                      'confidence': 0.99, // must clamp to 0.92
                      'reason': 'Договор поставки',
                    }),
                  },
                },
              ],
            }),
          );
        },
      );
      const cfg = AiRoutingConfig(
        mode: 'custom_api',
        baseUrl: 'https://llm.example.com/v1',
        model: 'gpt-4o-mini',
        apiKey: 'secret-token',
      );
      final ok = await router.classify(
        config: cfg,
        documentId: 'd-2',
        title: 'Договор №10',
        issuer: 'ООО Ромашка',
        docType: 'standard',
        filename: 'dogovor.pdf',
        ocrText: 'Договор поставки оборудования',
        folders: const [AiFolderOption(id: 'f-contract', path: 'Договоры')],
      );
      expect(authHeader, 'Bearer secret-token');
      expect(ok?.source, 'ai_api');
      expect(ok?.confidence, 0.92);

      replyId = 'invented-folder-id';
      router.clearCache();
      final rejected = await router.classify(
        config: cfg,
        documentId: 'd-2',
        title: 'Договор №10',
        issuer: 'ООО Ромашка',
        docType: 'standard',
        filename: 'dogovor.pdf',
        ocrText: 'Договор поставки оборудования',
        folders: const [AiFolderOption(id: 'f-contract', path: 'Договоры')],
      );
      expect(rejected, isNull);
    });
  });

  group('Upgraded offline TextTokenizer & LocalClassifier', () {
    test('expands domain synonyms and emits trigrams', () {
      final counts = TextTokenizer.documentTermCounts(
        title: 'Проверка пожнадзора АПС здания',
      );
      expect(counts.containsKey('мчс'), isTrue);
      expect(counts.containsKey('пожарн'), isTrue);
      expect(counts.containsKey('сигнализац'), isTrue);
      expect(
        counts.keys.any((k) => k.split(' ').length == 3),
        isTrue,
        reason: 'Expected trigram keys to be generated',
      );
    });

    test('rank applies hierarchical parent->child boost and returns alternatives', () {
      const classifier = LocalClassifier();
      final ranked = classifier.rank(
        docTermCounts: TextTokenizer.documentTermCounts(
          title: 'Пожарная безопасность АПС регламент ТО',
        ),
        terms: const [
          ClassifierTerm(folderId: 'root-pb', term: 'пожарн', manualWeight: 1.5),
          ClassifierTerm(folderId: 'child-aps', term: 'апс', manualWeight: 2.0),
          ClassifierTerm(folderId: 'child-aps', term: 'регламент', manualWeight: 1.0),
          ClassifierTerm(folderId: 'other', term: 'пожарн', manualWeight: 1.0),
        ],
        folderIds: const ['root-pb', 'child-aps', 'other'],
        parentByFolderId: const {
          'root-pb': null,
          'child-aps': 'root-pb',
          'other': null,
        },
        limit: 3,
      );
      expect(ranked.first.folderId, 'child-aps');
      expect(ranked.length, greaterThanOrEqualTo(2));
    });
  });
}
