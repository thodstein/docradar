import 'dart:io';

import 'package:docradar/app/app.dart';
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/router.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/inspection/inspection_mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory tmpRoot;

  setUp(() {
    EditableText.debugDeterministicCursor = true;
    tmpRoot = Directory.systemTemp.createTempSync('docradar_inspection_');
  });

  tearDown(() {
    EditableText.debugDeterministicCursor = false;
    try {
      if (tmpRoot.existsSync()) tmpRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<AppController> unlockedController() async {
    final c = newTestController(tmpRoot);
    await c.init();
    await c.createVault('Correct-Horse-9');
    c.acknowledgeRecoveryKey();
    return c;
  }

  testWidgets(
    'InspectionMode hides navigation/search/settings and exits only after password',
    (tester) async {
      tester.view.physicalSize = const Size(1320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late AppController c;
      late DocumentView shown;
      late DocumentView hidden;
      await tester.runAsync(() async {
        c = await unlockedController();
        shown = await c.repo.createDocument(
          const DocumentDraft(title: 'Показать проверяющему'),
        );
        hidden = await c.repo.createDocument(
          const DocumentDraft(title: 'Скрытый документ'),
        );
        await c.refresh();
        c.enterInspectionMode([shown.id], title: 'Проверка 2026');
      });
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
      });
      await tester.pumpWidget(DocRadarApp(controller: c));
      await idle(tester, rounds: 12);

      expect(find.byType(InspectionModeScreen), findsOneWidget);
      expect(find.text('Режим показа: Проверка 2026'), findsOneWidget);
      expect(find.text('Показать проверяющему'), findsOneWidget);
      expect(find.text('Скрытый документ'), findsNothing);
      expect(find.text('Настройки'), findsNothing);
      expect(find.text('Обзор'), findsNothing);
      expect(find.text('Поиск и команды'), findsNothing);
      expect(find.text('Реестр'), findsNothing);

      // Attempt to leave via the exit button: password dialog is required.
      await tester.tap(find.text('Выйти из режима').first);
      await idle(tester, rounds: 6);
      expect(find.text('Выход из режима показа'), findsOneWidget);
      expect(c.inspectionMode, isTrue);

      // Wrong password keeps the mode active.
      await tester.enterText(
        find.widgetWithText(TextField, 'Мастер-пароль'),
        'Wrong-Password-1',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Подтвердить'));
      await idle(tester, rounds: 8);
      expect(c.inspectionMode, isTrue);
      expect(find.text('Неверный мастер-пароль.'), findsOneWidget);

      // Correct password exits the mode and restores the normal shell.
      await tester.enterText(
        find.widgetWithText(TextField, 'Мастер-пароль'),
        'Correct-Horse-9',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Подтвердить'));
      await idle(tester, rounds: 12);
      expect(c.inspectionMode, isFalse);
      expect(find.byType(InspectionModeScreen), findsNothing);
      expect(find.text('Обзор'), findsWidgets);
      expect(c.canViewDocument(hidden.id), isTrue);
    },
  );

  testWidgets(
    'router blocks navigation to settings while inspection mode is active',
    (tester) async {
      tester.view.physicalSize = const Size(1320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late AppController c;
      await tester.runAsync(() async {
        c = await unlockedController();
        final doc = await c.repo.createDocument(
          const DocumentDraft(title: 'Единственный документ'),
        );
        await c.refresh();
        c.enterInspectionMode([doc.id], title: 'Пакет');
      });
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      final router = createAppRouter(c);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        AppScope(
          controller: c,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await idle(tester, rounds: 8);
      expect(find.byType(InspectionModeScreen), findsOneWidget);
      router.go('/settings');
      await idle(tester, rounds: 8);
      expect(find.byType(InspectionModeScreen), findsOneWidget);
      expect(find.text('Тема оформления'), findsNothing);
      router.go('/registry');
      await idle(tester, rounds: 8);
      expect(find.byType(InspectionModeScreen), findsOneWidget);
      expect(find.text('Единственный документ'), findsOneWidget);
    },
  );
}
