import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as d;
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/platform/app_paths_resolver.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/presentation/archive_mobile_screen.dart';
import 'package:docradar/features/archive/presentation/routing_rules_screen.dart';
import 'package:docradar/features/archive/presentation/widgets/routing_suggestion_bar.dart';
import 'package:docradar/ui/screens/sync_screen.dart';
import 'package:docradar/ui/widgets/duplicate_resolution_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_s14_');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'Mobile Archive scope chips, Portable WebDAV banner, Duplicate dialog & AI Routing card work',
    (tester) async {
      final resolver = AppPathsResolver.resolve(
        executablePath: '${root.path}/docradar.exe',
        markerExists: true,
        portableDataOverride: Directory('${root.path}/data'),
      );
      final controller = (await tester.runAsync(() async {
        final c = AppController(
          pathsResolver: resolver,
          secureStore: MemoryKeyStore(),
          kdfParams: KdfParams.fast,
          useLocalAuth: false,
        );
        await c.init();
        await c.updateSettings((s) {
          s.autoUpdateEnabled = false;
          s.autoUpdateOnlineEnabled = false;
        });
        await c.createVault('Correct-Horse-9');
        c.acknowledgeRecoveryKey();
        return c;
      }))!;
      addTearDown(() => controller.dispose());

      // 1. Mobile Archive scope chips fit at 390x844.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: ArchiveMobileScreen()),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('mobile-scope-folder')), findsOneWidget);
      expect(find.byKey(const Key('mobile-scope-archive')), findsOneWidget);
      expect(find.byKey(const Key('mobile-scope-all')), findsOneWidget);
      await tester.tap(find.byKey(const Key('mobile-scope-all')));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 2. Portable WebDAV HTTPS banner shows on SyncScreen.
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: SyncScreen()),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('portable-webdav-banner')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. AI Routing card switches modes and presets cleanly.
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: RoutingRulesScreen()),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('ai-routing-card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-mode-local')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(find.byKey(const Key('ai-preset-ollama')), findsOneWidget);
      expect(find.byKey(const Key('ai-redact-pii-switch')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 4. Duplicate resolution 3-way dialog returns chosen action.
      DuplicateResolutionAction? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: DocRadarTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  chosen = await showDuplicateResolutionDialog(
                    ctx,
                    filename: 'scan.pdf',
                    existingTitle: 'Акт ПБ',
                    existingFolderPath: 'ПБ / 2026',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dup-action-skip')), findsOneWidget);
      expect(find.byKey(const Key('dup-action-open')), findsOneWidget);
      expect(find.byKey(const Key('dup-action-add')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dup-action-add')));
      await tester.pumpAndSettle();
      expect(chosen, DuplicateResolutionAction.addAnyway);

      // 5. RoutingSuggestionBar renders AI source tag and 1-click alternative chip.
      final wsId = controller.workspaces.first.id;
      final (primaryFolder, altFolder, suggestedDoc) = (await tester.runAsync(
        () async {
          final f1 = await controller.archiveRepo.createFolder(
            workspaceId: wsId,
            name: 'ПБ',
          );
          final f2 = await controller.archiveRepo.createFolder(
            workspaceId: wsId,
            name: 'ТБ',
          );
          final doc = await controller.repo.createDocument(
            DocumentDraft(
              workspaceId: wsId,
              title: 'Акт проверки ИИ',
              docType: 'act',
            ),
          );
          await controller.repo.patchDocument(
            doc.id,
            DocumentsCompanion(
              autoRoutedRuleId: const d.Value('ai_local'),
              routingConfidence: const d.Value(0.72),
              routingConfirmed: const d.Value(0),
              customFieldsJson: d.Value(
                jsonEncode({
                  'routing_suggestion_path': 'ПБ',
                  'routing_suggestion_folder_id': f1.id,
                  'routing_suggestion_rule_id': 'ai_local',
                  'routing_suggestion_source': 'ai_local',
                  'routing_suggestion_alternatives': [
                    {
                      'folder_id': f1.id,
                      'resolved_path': 'ПБ',
                      'confidence': 0.72,
                      'source': 'ai_local',
                    },
                    {
                      'folder_id': f2.id,
                      'resolved_path': 'ТБ',
                      'confidence': 0.64,
                      'source': 'taxonomy',
                    },
                  ],
                }),
              ),
            ),
          );
          await controller.refresh();
          return (f1, f2, controller.viewById(doc.id)!);
        },
      ))!;

      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: Scaffold(body: RoutingSuggestionBar(view: suggestedDoc)),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('Локальный ИИ'), findsOneWidget);
      expect(find.byKey(Key('routing-alt-${altFolder.id}')), findsOneWidget);
      expect(find.byKey(Key('routing-alt-${primaryFolder.id}')), findsNothing);
      expect(controller.busy, isFalse);
      await tester.tap(find.byKey(Key('routing-alt-${altFolder.id}')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 200; i++) {
        final current = controller.viewById(suggestedDoc.id);
        if (current != null &&
            current.doc.folderId == altFolder.id &&
            current.doc.routingConfirmed == 1) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      final updated = controller.viewById(suggestedDoc.id)!;
      expect(updated.doc.folderId, altFolder.id);
      expect(updated.doc.routingConfirmed, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        await controller.lock();
        await controller.db?.close();
      });
    },
  );
}
