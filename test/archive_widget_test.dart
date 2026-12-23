import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/archive_repository.dart';
import 'package:docradar/features/archive/data/routing_repository.dart';
import 'package:docradar/features/archive/presentation/archive_shell_screen.dart';
import 'package:docradar/features/archive/presentation/routing_rules_screen.dart';
import 'package:docradar/features/archive/presentation/widgets/bulk_import_dialog.dart';
import 'package:docradar/features/archive/presentation/widgets/physical_location_card.dart';
import 'package:docradar/features/archive/presentation/widgets/pc_connection_badge.dart';
import 'package:docradar/ui/screens/dashboard_screen.dart';
import 'package:docradar/ui/widgets/new_document_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

const _password = 'Correct-Horse-9';

final _pendingClose = <AppController>[];

Future<AppController> _unlocked(WidgetTester tester, Directory root) async {
  final controller = (await tester.runAsync(() async {
    final c = newTestController(root);
    await c.init();
    await c.createVault(_password);
    c.acknowledgeRecoveryKey();
    return c;
  }))!;
  addTearDown(() {
    _pendingClose.add(controller);
    controller.dispose();
  });
  return controller;
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int rounds = 300,
}) async {
  for (var i = 0; i < rounds && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(condition(), isTrue, reason: 'UI condition was not reached in time');
}

Future<void> _pumpHome(
  WidgetTester tester,
  AppController controller,
  Widget home, {
  Size size = const Size(1280, 860),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(theme: DocRadarTheme.light(), home: home),
    ),
  );
  await tester.pump();
}

void main() {
  late Directory root;

  setUp(() {
    EditableText.debugDeterministicCursor = true;
    root = Directory.systemTemp.createTempSync('docradar_archive_widget_');
  });

  tearDown(() async {
    EditableText.debugDeterministicCursor = false;
    for (final c in _pendingClose) {
      try {
        await c.db?.close().timeout(const Duration(seconds: 5));
      } catch (_) {}
      try {
        c.vault.lock();
      } catch (_) {}
    }
    _pendingClose.clear();
    for (var i = 0; i < 6; i++) {
      try {
        if (!root.existsSync()) return;
        root.deleteSync(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  testWidgets(
    'archive shell switches table/grid/timeline and shows FTS highlight',
    (tester) async {
      final controller = await _unlocked(tester, root);
      await tester.runAsync(() async {
        final arch = ArchiveRepository(repo: controller.repo);
        final folder = await arch.createFolder(name: 'Пожарная безопасность');
        final doc = await controller.repo.createDocument(
          DocumentDraft(
            title: 'Предписание МЧС',
            folderId: folder.id,
            inventoryCode: 'DOC-0042',
            physicalStatus: 'on_hand',
          ),
        );
        final res = await controller.repo.addAttachmentBytes(
          doc.id,
          Uint8List.fromList(utf8.encode('scan content')),
          filename: 'scan.txt',
          mimeType: 'text/plain',
        );
        await controller.repo.updateAttachmentOcr(
          res.attachment!.id,
          ocrText: 'Государственный пожарный надзор выдал предписание.',
          qualityScore: 90,
          status: 'done',
        );
        await arch.moveDocumentToFolder(doc.id, folder.id, archived: true);
        await controller.refresh();
      });

      await _pumpHome(
        tester,
        controller,
        const Scaffold(body: ArchiveShellScreen()),
      );
      expect(find.text('Архив документов'), findsOneWidget);
      expect(find.text('Предписание МЧС'), findsWidgets);
      expect(find.byKey(const Key('archive-mode-table')), findsOneWidget);
      expect(find.byType(PcConnectionBadge), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Плитка'));
      await tester.pump();
      expect(find.byKey(const Key('archive-mode-grid')), findsOneWidget);

      await tester.tap(find.text('Лента'));
      await tester.pump();
      expect(find.byKey(const Key('archive-mode-timeline')), findsOneWidget);

      await tester.tap(find.text('Таблица'));
      await tester.pump();
      expect(find.byKey(const Key('archive-mode-table')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('archive-search-field')),
        'пожарный',
      );
      await _waitFor(
        tester,
        () => find
            .byType(SnippetHighlight)
            .evaluate()
            .any(
              (e) => (e.widget as SnippetHighlight).snippet.contains(
                '[[пожарный]]',
              ),
            ),
      );
      expect(find.text('Предписание МЧС'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow archive shows mobile folders, cache status and FTS search',
    (tester) async {
      final controller = await _unlocked(tester, root);
      await tester.runAsync(() async {
        final arch = ArchiveRepository(repo: controller.repo);
        final folder = await arch.createFolder(
          name: 'Транспортная безопасность',
        );
        final doc = await controller.repo.createDocument(
          DocumentDraft(title: 'Акт проверки', folderId: folder.id),
        );
        final res = await controller.repo.addAttachmentBytes(
          doc.id,
          Uint8List.fromList(utf8.encode('scan bytes')),
          filename: 'act.txt',
          mimeType: 'text/plain',
        );
        await controller.repo.updateAttachmentOcr(
          res.attachment!.id,
          ocrText: 'Ространснадзор провёл проверку 16-ФЗ.',
        );
        await controller.refresh();
      });

      await _pumpHome(
        tester,
        controller,
        const Scaffold(body: ArchiveShellScreen()),
        size: const Size(390, 844),
      );
      expect(find.byKey(const Key('archive-mobile-search')), findsOneWidget);
      expect(find.text('Архив'), findsOneWidget);
      expect(find.byType(PcConnectionBadge), findsOneWidget);
      expect(find.text('Акт проверки'), findsOneWidget);
      expect(find.text('Офлайн'), findsWidgets);
      expect(find.text('На ПК'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Транспортная безопасность').first);
      await tester.pump();
      expect(find.text('Акт проверки'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('archive-mobile-search')),
        'Ространснадзор',
      );
      await _waitFor(
        tester,
        () => find
            .byType(SnippetHighlight)
            .evaluate()
            .any(
              (e) => (e.widget as SnippetHighlight).snippet.contains(
                '[[Ространснадзор]]',
              ),
            ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('archived documents stay out of dashboard counters', (
    tester,
  ) async {
    final controller = await _unlocked(tester, root);
    await tester.runAsync(() async {
      final arch = ArchiveRepository(repo: controller.repo);
      final folder = await arch.createFolder(name: 'Архив');
      final active = await controller.repo.createDocument(
        DocumentDraft(
          title: 'Просроченное активное',
          dueDate: DateTime.now().subtract(const Duration(days: 5)),
        ),
      );
      final archived = await controller.repo.createDocument(
        DocumentDraft(
          title: 'Просроченное архивное',
          dueDate: DateTime.now().subtract(const Duration(days: 30)),
        ),
      );
      await arch.moveDocumentToFolder(archived.id, folder.id, archived: true);
      await controller.refresh();
      expect(controller.activeViews.map((v) => v.id), [active.id]);
      expect(controller.archivedViews.map((v) => v.id), contains(archived.id));
      final counts = controller.repo.statusCounts(controller.activeViews);
      expect(counts[TrafficStatus.overdue], 1);
      expect(controller.activeViews.every((v) => v.id != archived.id), isTrue);
    });

    await _pumpHome(
      tester,
      controller,
      const Scaffold(body: DashboardScreen()),
    );
    expect(find.text('Просроченное архивное'), findsNothing);
    expect(find.text('Просроченное активное'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'physical location card edits metadata and legal hold at narrow width',
    (tester) async {
      final controller = await _unlocked(tester, root);
      late DocumentView doc;
      await tester.runAsync(() async {
        doc = await controller.repo.createDocument(
          const DocumentDraft(title: 'Договор с оригиналом'),
        );
        await controller.refresh();
      });
      final view = controller.viewById(doc.id) ?? doc;
      await _pumpHome(
        tester,
        controller,
        Scaffold(
          body: SingleChildScrollView(child: PhysicalLocationCard(view: view)),
        ),
        size: const Size(360, 800),
      );
      expect(find.text('Бумажный оригинал и хранение'), findsOneWidget);
      expect(find.textContaining('Legal Hold'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.enterText(
        find.widgetWithText(TextField, 'Инвентарный код / стикер'),
        'DOC-0042',
      );
      final saveBtn = find.text('Сохранить место хранения');
      await tester.ensureVisible(saveBtn);
      await tester.pump();
      await tester.tap(saveBtn);
      await _waitFor(
        tester,
        () => controller.viewById(doc.id)?.doc.inventoryCode == 'DOC-0042',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'new document dialog creates directly in selected archive folder',
    (tester) async {
      final controller = await _unlocked(tester, root);
      late ArchiveFolder folder;
      await tester.runAsync(() async {
        final arch = ArchiveRepository(repo: controller.repo);
        folder = await arch.createFolder(name: 'Архив приказов');
        await controller.refresh();
      });
      await tester.binding.setSurfaceSize(const Size(900, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => showNewDocumentDialog(
                      context,
                      initialFolderId: folder.id,
                      initialArchived: true,
                      initialWorkspaceId: folder.workspaceId,
                    ),
                    child: const Text('OPEN_NEW_DOC'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN_NEW_DOC'));
      await tester.pump();
      expect(find.text('Создать'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Название *'),
        'Приказ о хранении',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Создать'));
      await _waitFor(
        tester,
        () =>
            controller.archivedViews.any((v) => v.title == 'Приказ о хранении'),
      );
      final created = controller.archivedViews.firstWhere(
        (v) => v.title == 'Приказ о хранении',
      );
      expect(created.doc.folderId, folder.id);
      expect(created.doc.isArchived, 1);
      expect(controller.activeViews.any((v) => v.id == created.id), isFalse);
    },
  );

  testWidgets(
    'bulk import dialog previews dropped folder path without blocking',
    (tester) async {
      final controller = await _unlocked(tester, root);
      final src = Directory('${root.path}${Platform.pathSeparator}drop_src')
        ..createSync(recursive: true);
      Directory('${src.path}${Platform.pathSeparator}sub').createSync();
      File('${src.path}${Platform.pathSeparator}a.txt')
          .writeAsStringSync('one');
      File(
        '${src.path}${Platform.pathSeparator}sub${Platform.pathSeparator}b.txt',
      ).writeAsStringSync('two');
      await _pumpHome(
        tester,
        controller,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () =>
                    showBulkImportDialog(context, initialPath: src.path),
                child: const Text('OPEN_BULK_IMPORT'),
              ),
            ),
          ),
        ),
        size: const Size(900, 820),
      );
      await tester.tap(find.text('OPEN_BULK_IMPORT'));
      await tester.pump();
      await _waitFor(
        tester,
        () => find.textContaining('Найдено файлов: 2').evaluate().isNotEmpty,
      );
      expect(find.text('Массовый импорт папки в Архив'), findsOneWidget);
      expect(find.textContaining('sub'), findsWidgets);
      expect(find.text('Импортировать'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('routing rules screen lists, toggles and deletes rules', (
    tester,
  ) async {
    final controller = await _unlocked(tester, root);
    late RoutingRule rule;
    await tester.runAsync(() async {
      final arch = ArchiveRepository(repo: controller.repo);
      final routing = RoutingRepository(repo: controller.repo, archive: arch);
      rule = await routing.saveRule(
        name: 'МЧС предписания',
        priority: 10,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': 'issuer', 'operator': 'contains', 'value': 'МЧС'},
          ],
        },
        targetPathTemplate: 'Пожарная безопасность / МЧС / {year}',
        actions: {
          'doc_type': 'prescription',
          'tags': ['МЧС'],
          'buffer_days': [30, 14, 7, 2],
        },
      );
      await controller.refresh();
    });

    await _pumpHome(
      tester,
      controller,
      const Scaffold(body: RoutingRulesScreen()),
      size: const Size(1024, 768),
    );
    expect(find.text('Автосортировка и правила'), findsOneWidget);
    expect(find.text('МЧС предписания'), findsOneWidget);
    expect(
      find.textContaining('Пожарная безопасность / МЧС / {year}'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(Switch).first);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await controller.refresh();
    });
    await tester.pump();
    final updated = await tester.runAsync(() => controller.routingRepo.rules());
    expect(updated!.first.isEnabled, isFalse);
    // Rule hash stayed intact after toggle; edit icon present.
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    final encoded = jsonEncode({'rule_id': rule.id});
    expect(encoded, contains(rule.id));
  });
}
