import 'dart:convert';
import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/settings.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/crypto/vault_manager.dart';
import 'package:docradar/core/power/power_models.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/ui/screens/power_schedule_screen.dart';
import 'package:docradar/ui/widgets/ai_vault_qa_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  int maxRounds = 80,
}) async {
  for (var i = 0; i < maxRounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
    if (predicate()) return;
  }
}

void main() {
  test('AppSettings persists tgBridgeChatId and tgBridgeTopicIds', () {
    final original = AppSettings(
      tgBridgeChatId: '-1001234567890',
      tgBridgeTopicIds: const {'DELTA': 10, 'CONTROL': 42},
    );
    final decoded = AppSettings.fromJson(original.toJson());
    expect(decoded.tgBridgeChatId, '-1001234567890');
    expect(decoded.tgBridgeTopicIds, {'DELTA': 10, 'CONTROL': 42});
  });

  testWidgets(
    'PowerAndBridgeScreen, persistent RAG chat UI & fuzzy runSearch work end-to-end',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final root = Directory.systemTemp.createTempSync('docradar_v22_ui_');
      addTearDown(() {
        try {
          if (root.existsSync()) root.deleteSync(recursive: true);
        } catch (_) {}
      });

      final controller = AppController(
        rootDirOverride: root,
        secureStore: MemorySecureKeyStore(),
        kdfParams: KdfParams.fast,
        useLocalAuth: false,
      );
      addTearDown(controller.dispose);

      await tester.runAsync(() async {
        await controller.init();
        await controller.createVault('Master#Pass22!');
        final doc = await controller.repo.createDocument(
          const DocumentDraft(
            docType: 'prescription',
            title: 'Предписание МЧС № 77',
          ),
        );
        await controller.assignDocumentAsn(doc.id);
        await controller.savePowerSchedule(
          triggerMode: PowerTriggerMode.interval,
          cronOrTimeExpression: '6',
          activeDurationMinutes: 45,
        );
        await controller.saveAiProvider(
          name: 'Local Ollama Test',
          providerType: 'local_ollama',
          endpointOrBotUsername: 'http://127.0.0.1:11434',
          modelId: 'qwen2.5:7b',
          priorityOrder: 1,
        );
      });

      // Fuzzy OCR-typo & ASN search via AppController.runSearch.
      final fuzzyHits = await tester.runAsync(
        () => controller.runSearch('предлисание'),
      );
      expect(fuzzyHits, isNotEmpty);
      expect(fuzzyHits!.first.doc.title, contains('Предписание МЧС'));

      final asnHits = await tester.runAsync(
        () => controller.runSearch('ASN-0001'),
      );
      expect(asnHits, isNotEmpty);
      expect(asnHits!.first.doc.asnNumber, 1);

      // Render PowerAndBridgeScreen & enqueue signed STATUS command.
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: const MaterialApp(
            home: Scaffold(body: PowerAndBridgeScreen()),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () =>
            find.textContaining('Каждые N часов').evaluate().isNotEmpty &&
            find.textContaining('S4 Hibernate').evaluate().isNotEmpty,
        maxRounds: 160,
      );
      expect(find.byKey(const Key('omnicore-status-card')), findsOneWidget);
      expect(find.byKey(const Key('power-module-card')), findsOneWidget);
      expect(find.byKey(const Key('tg-bridge-card')), findsOneWidget);
      expect(find.byKey(const Key('tg-flush-queue-btn')), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('tg-enqueue-status-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tg-enqueue-status-btn')));
      await _pumpUntil(
        tester,
        () => find.textContaining('STATUS добавлена').evaluate().isNotEmpty,
        maxRounds: 160,
      );
      final stats = await tester.runAsync(() => controller.tgBridgeStats());
      expect(stats!.pending, 1);
      await tester.ensureVisible(find.textContaining('В очереди: 1'));
      await tester.pumpAndSettle();
      expect(find.textContaining('В очереди: 1'), findsOneWidget);

      // Render AiVaultQaDialog and verify persistent RAG mode chip appears.
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const Key('open-qa'),
                    onPressed: () => showAiVaultQaDialog(
                      ctx,
                      contexts: const [],
                      heading: 'RAG-чат по архиву',
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-qa')));
      await _pumpUntil(
        tester,
        () => find.byKey(const Key('ai-qa-mode-rag')).evaluate().isNotEmpty,
      );
      expect(find.byKey(const Key('ai-qa-mode-rag')), findsOneWidget);
      expect(find.byKey(const Key('ai-rag-new-session-btn')), findsOneWidget);

      // Cleanly verify jsonDecode doesn't break any serialized settings blob.
      final roundTrip = jsonDecode(jsonEncode(controller.settings.toJson()));
      expect(roundTrip, isA<Map<String, dynamic>>());
    },
  );
}
