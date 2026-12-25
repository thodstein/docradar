import 'dart:io';

import 'package:docradar/app/app.dart';
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/domain/smart_folder_query.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

final _pendingClose = <AppController>[];

void main() {
  late Directory tmpRoot;

  setUp(() {
    EditableText.debugDeterministicCursor = true;
    tmpRoot = Directory.systemTemp.createTempSync('docradar_mobile_');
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
    try {
      if (tmpRoot.existsSync()) tmpRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'mobile registry hides locked private docs, opens preview sheet, and settings fit',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = newTestController(tmpRoot);
      addTearDown(() {
        _pendingClose.add(controller);
      });
      await tester.pumpWidget(DocRadarApp(controller: controller));
      await waitUntil(tester, () => controller.stage != VaultStage.loading);
      await idle(tester, rounds: 8);

      // Онбординг на узком экране: форма создания хранилища доступна сразу.
      expect(find.text('Создайте хранилище'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Мастер-пароль'),
        'Correct-Horse-9',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Повторите пароль'),
        'Correct-Horse-9',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Создать хранилище'));
      await settle(tester, controller);
      await idle(tester, rounds: 8);
      expect(find.text('Ключ восстановления'), findsOneWidget);
      await tester.ensureVisible(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      final continueBtn = find.widgetWithText(
        FilledButton,
        'Хранилище создано — перейти в приложение',
      );
      await tester.ensureVisible(continueBtn);
      await tester.pump();
      await tester.tap(continueBtn);
      await idle(tester, rounds: 10);

      // Создаём публичный документ и документ в приватном пространстве, затем запираем его PIN.
      await tester.runAsync(() async {
        final publicDoc = await controller.repo.createDocument(
          DocumentDraft(title: 'Public doc', dueDate: DateTime(2027, 1, 15)),
        );
        expect(publicDoc.title, 'Public doc');
        final privateWs = await controller.repo.createWorkspace(
          'Приватный отдел',
        );
        await controller.repo.createDocument(
          DocumentDraft(
            workspaceId: privateWs.id,
            title: 'Secret doc',
            dueDate: DateTime(2027, 1, 20),
          ),
        );
        await controller.setWorkspacePrivacy(
          privateWs,
          isPrivate: true,
          pin: '1234',
        );
        await controller.refresh();
        expect(
          controller.lockedPrivateWorkspaces.map((w) => w.id),
          contains(privateWs.id),
        );
      });
      await idle(tester, rounds: 6);
      expect(tester.takeException(), isNull);
      expect(
        controller.visibleViews.map((v) => v.title),
        contains('Public doc'),
      );
      expect(
        controller.visibleViews.map((v) => v.title),
        isNot(contains('Secret doc')),
      );

      // Реестр на мобильном: видимый документ читаем, скрытый отсутствует.
      await tester.tap(find.text('Реестр').last);
      await idle(tester, rounds: 10);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.text('Public doc'), findsOneWidget);
      expect(find.text('Secret doc'), findsNothing);

      // Кнопка предпросмотра на узком экране открывает bottom sheet, а не молчит.
      final previewBtn = find.byTooltip('Предпросмотр и OCR');
      expect(previewBtn, findsWidgets);
      await tester.ensureVisible(previewBtn.first);
      await tester.pump();
      await tester.tap(previewBtn.first);
      await idle(tester, rounds: 8);
      expect(tester.takeException(), isNull);
      expect(find.text('Предпросмотр'), findsOneWidget);
      await tester.tap(find.byTooltip('Закрыть предпросмотр'));
      await idle(tester, rounds: 20);

      // Мобильное меню «Ещё» содержит Матрицу, Журнал не показывает скрытый документ.
      await tester.tap(find.byTooltip('Ещё'));
      await idle(tester, rounds: 24);
      expect(find.text('Матрица контроля'), findsOneWidget);
      await tester.tap(find.text('Журнал действий'));
      await idle(tester, rounds: 20);
      expect(tester.takeException(), isNull);
      expect(find.text('Secret doc'), findsNothing);

      // Корзина: удалённый документ виден, восстанавливается из UI; скрытый документ отсутствует.
      await tester.runAsync(() async {
        final pub = controller.visibleViews.firstWhere(
          (v) => v.title == 'Public doc',
        );
        await controller.repo.softDeleteDocument(pub.id);
        await controller.refresh();
      });
      await idle(tester, rounds: 8);
      await tester.tap(find.byTooltip('Ещё'));
      await idle(tester, rounds: 24);
      await tester.tap(find.text('Корзина'));
      await idle(tester, rounds: 20);
      expect(tester.takeException(), isNull);
      expect(find.text('Public doc'), findsOneWidget);
      expect(find.text('Secret doc'), findsNothing);
      final restoreBtn = find.widgetWithText(FilledButton, 'Восстановить');
      expect(restoreBtn, findsOneWidget);
      await tester.ensureVisible(restoreBtn);
      await tester.pump();
      await tester.tap(restoreBtn);
      await waitUntil(tester, () => controller.trashedViews.isEmpty);
      await idle(tester, rounds: 8);
      expect(tester.takeException(), isNull);
      expect(controller.trashedViews, isEmpty);
      expect(
        controller.visibleViews.map((v) => v.title),
        contains('Public doc'),
      );

      // Менеджер тегов: экран /tags доступен из мобильного меню, тег
      // переименовывается и получает цвет без переполнений.
      await tester.runAsync(() async {
        final pub = controller.visibleViews.firstWhere(
          (v) => v.title == 'Public doc',
        );
        await controller.repo.setDocumentTags(pub.id, ['важное']);
        await controller.refresh();
      });
      await idle(tester, rounds: 8);
      await tester.tap(find.byTooltip('Ещё'));
      await idle(tester, rounds: 24);
      await tester.tap(find.text('Теги и метки'));
      await idle(tester, rounds: 20);
      expect(tester.takeException(), isNull);
      expect(find.text('#важное'), findsOneWidget);
      await tester.tap(find.byTooltip('Переименовать и настроить цвет'));
      await idle(tester, rounds: 20);
      await tester.enterText(find.byType(TextField).last, 'Срочный');
      final redChip = find.ancestor(
        of: find.text('Красный'),
        matching: find.byType(ChoiceChip),
      );
      await tester.ensureVisible(redChip);
      await idle(tester, rounds: 12);
      await tester.tap(redChip);
      await tester.pump();
      expect(tester.widget<ChoiceChip>(redChip).selected, isTrue);
      await idle(tester, rounds: 4);
      await tester.tap(find.widgetWithText(FilledButton, 'Сохранить'));
      await idle(tester, rounds: 40);
      expect(tester.takeException(), isNull);
      final tagsNow = controller.manageableTags
          .map((t) => '${t.name}|${t.colorHex}')
          .toList();
      expect(tagsNow, contains('Срочный|#B42318'));

      // Карточка документа: цветной тег в шапке и snooze напоминания не меняет срок.
      await tester.tap(find.text('Реестр').last);
      await idle(tester, rounds: 20);
      final publicRow = find.text('Public doc');
      await tester.ensureVisible(publicRow);
      await tester.pump();
      await tester.tap(publicRow);
      await idle(tester, rounds: 20);
      expect(tester.takeException(), isNull);
      expect(find.text('#Срочный'), findsWidgets);
      final docMenu = find.byIcon(Icons.more_horiz_rounded).last;
      await tester.ensureVisible(docMenu);
      await tester.pump();
      await tester.tap(docMenu);
      await idle(tester, rounds: 24);
      await tester.tap(find.text('Отложить напоминание…'));
      await idle(tester, rounds: 20);
      expect(find.text('Через 1 час'), findsOneWidget);
      await tester.tap(find.text('Через 1 час'));
      await idle(tester, rounds: 24);
      expect(tester.takeException(), isNull);
      final pubAfter = controller.visibleViews.firstWhere(
        (v) => v.title == 'Public doc',
      );
      expect(controller.reminderSnoozeUntil(pubAfter.id), isNotNull);
      expect(pubAfter.dueDate, DateTime(2027, 1, 15));

      // Настройки на мобильном открываются без переполнений.
      await tester.tap(find.text('Реестр').last);
      await idle(tester, rounds: 20);
      await tester.tap(find.byTooltip('Ещё'));
      await idle(tester, rounds: 24);
      await tester.tap(find.text('Настройки'));
      await idle(tester, rounds: 20);
      expect(tester.takeException(), isNull);
      expect(find.text('Тема оформления'), findsOneWidget);
      expect(find.text('Акцентный цвет'), findsOneWidget);

      // Архив на мобильном показывает умные папки без переполнений на 390x844.
      await tester.runAsync(() async {
        await controller.archiveRepo.saveSmartFolder(
          name: 'Без бумаги',
          query: const SmartFolderQuery(onlyWithoutPaper: true),
          icon: 'cloud_off',
          id: 'mobile_sf_test',
        );
        await controller.refresh();
      });
      await tester.tap(find.byTooltip('Ещё'));
      await idle(tester, rounds: 24);
      await tester.tap(find.text('Архив документов'));
      await idle(tester, rounds: 20);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('mobile-smart-folder-mobile_sf_test')),
        findsOneWidget,
      );
      await tester.runAsync(() async {
        try {
          await controller.db?.close();
        } catch (_) {}
        controller.vault.lock();
      });
    },
  );
}
