import 'dart:io';

import 'package:docradar/app/app.dart';
import 'package:docradar/app/app_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory tmpRoot;

  setUp(() {
    EditableText.debugDeterministicCursor = true;
    tmpRoot = Directory.systemTemp.createTempSync('docradar_lock_widget_');
  });

  tearDown(() {
    EditableText.debugDeterministicCursor = false;
    try {
      if (tmpRoot.existsSync()) tmpRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'блокировка: неверный пароль отклоняется, верный открывает обзор',
    (tester) async {
      tester.view.physicalSize = const Size(1320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Создаём хранилище штатным путём через интерфейс, затем блокируем его.
      final controller = newTestController(tmpRoot);
      await tester.pumpWidget(DocRadarApp(controller: controller));
      await waitUntil(tester, () => controller.stage != VaultStage.loading);
      await idle(tester, rounds: 4);
      await tester.pumpAndSettle();
      expect(controller.stage, VaultStage.onboarding);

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
      await tester.pumpAndSettle();
      expect(controller.stage, VaultStage.unlocked);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(
        find.widgetWithText(
          FilledButton,
          'Хранилище создано — перейти в приложение',
        ),
      );
      await idle(tester);
      expect(controller.stage, VaultStage.unlocked);

      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Заблокировать').first,
      );
      await waitUntil(tester, () => controller.stage == VaultStage.locked);
      await idle(tester, rounds: 8);
      expect(controller.stage, VaultStage.locked);
      expect(controller.isUnlocked, isFalse);
      await tester.pumpAndSettle();

      expect(find.text('Хранилище заблокировано'), findsOneWidget);

      // Неверный пароль: остаёмся на экране блокировки и видим сообщение.
      await tester.enterText(
        find.widgetWithText(TextField, 'Мастер-пароль'),
        'Wrong-Password-1',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Открыть хранилище'));
      await settle(tester, controller);
      await idle(tester, rounds: 6);
      expect(controller.stage, VaultStage.locked);
      expect(find.text('Хранилище заблокировано'), findsOneWidget);

      // Верный пароль открывает хранилище и оболочку приложения.
      await tester.enterText(
        find.widgetWithText(TextField, 'Мастер-пароль'),
        'Correct-Horse-9',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Открыть хранилище'));
      await waitUntil(
        tester,
        () => controller.stage == VaultStage.unlocked && !controller.busy,
      );
      await settle(tester, controller);
      await idle(tester);
      expect(controller.stage, VaultStage.unlocked);
      expect(controller.isUnlocked, isTrue);
      expect(find.text('Обзор'), findsWidgets);

      // Повторная блокировка из интерфейса.
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Заблокировать').first,
      );
      await waitUntil(tester, () => controller.stage == VaultStage.locked);
      await idle(tester, rounds: 8);
      expect(controller.stage, VaultStage.locked);
      expect(find.text('Хранилище заблокировано'), findsOneWidget);
    },
  );
}
