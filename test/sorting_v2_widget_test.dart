import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/presentation/routing_rules_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_sortv2_');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('RoutingRulesScreen opens custom FolderSets and Semantic Grouping dialogs', (tester) async {
    final controller = (await tester.runAsync(() async {
      final c = AppController(
        rootDirOverride: root,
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
      final ws = c.workspaces.first.id;
      await c.repo.createDocument(
        DocumentDraft(workspaceId: ws, title: 'Акт проверки МЧС АПС'),
      );
      await c.repo.createDocument(
        DocumentDraft(workspaceId: ws, title: 'Предписание МЧС АПС'),
      );
      await c.repo.createDocument(
        DocumentDraft(workspaceId: ws, title: 'Счёт НДС УПД'),
      );
      await c.refresh();
      return c;
    }))!;
    addTearDown(() => controller.dispose());

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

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
    expect(find.byKey(const Key('routing-folder-sets-btn')), findsOneWidget);
    expect(find.byKey(const Key('routing-semantic-group-btn')), findsOneWidget);
    expect(
      find.byKey(const Key('routing-rebuild-classifier-btn')),
      findsOneWidget,
    );

    // 1. Open FolderSets dialog, create a custom folder set.
    await tester.tap(find.byKey(const Key('routing-folder-sets-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('folder-set-create-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('folder-set-name-field')),
      'Бухгалтерия',
    );
    await tester.tap(find.byKey(const Key('folder-set-save-btn')));
    for (var i = 0; i < 200; i++) {
      if (find.byKey(const Key('folder-set-save-btn')).evaluate().isEmpty &&
          controller.folderSets.isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    await tester.pumpAndSettle();
    expect(controller.folderSets.length, 1);
    expect(controller.folderSets.first.name, 'Бухгалтерия');
    expect(find.byKey(const Key('folder-set-save-btn')), findsNothing);
    // Close FolderSetsDialog via Navigator (dismissing any SnackBar overlay first).
    ScaffoldMessenger.of(
      tester.element(find.byKey(const Key('folder-sets-close-btn'))),
    ).clearSnackBars();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('folder-sets-close-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('folder-sets-close-btn')), findsNothing);

    // 2. Open Semantic Grouping dialog, wait for offline clusters, apply.
    await tester.tap(find.byKey(const Key('routing-semantic-group-btn')));
    for (var i = 0; i < 100; i++) {
      if (find.byKey(const Key('semantic-apply-btn')).evaluate().isNotEmpty &&
          find.textContaining('Применить (').evaluate().isNotEmpty) {
        final btn = tester.widget<FilledButton>(
          find.byKey(const Key('semantic-apply-btn')),
        );
        if (btn.onPressed != null) break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(find.byKey(const Key('semantic-granularity-broad')), findsOneWidget);
    expect(find.byKey(const Key('semantic-apply-btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('semantic-apply-btn')));
    for (var i = 0; i < 120; i++) {
      if (controller.archiveFolders.isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(controller.archiveFolders, isNotEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() async {
      await controller.lock();
      await controller.db?.close();
    });
  });
}
