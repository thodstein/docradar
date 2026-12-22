import 'dart:io';

import 'package:docradar/app/app.dart';
import 'package:docradar/app/app_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory tmpRoot;

  setUp(() {
    // Без мигающего курсора: иначе таймер курсора в автофокусных полях не даёт
    // pumpAndSettle() завершиться.
    EditableText.debugDeterministicCursor = true;
    tmpRoot = Directory.systemTemp.createTempSync('docradar_widget_');
  });

  tearDown(() {
    EditableText.debugDeterministicCursor = false;
    try {
      if (tmpRoot.existsSync()) tmpRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'полный цикл: онбординг → создание хранилища → ключ восстановления → обзор → разделы → блокировка',
    (tester) async {
      tester.view.physicalSize = const Size(1320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = newTestController(tmpRoot);
      await tester.pumpWidget(DocRadarApp(controller: controller));
      await waitUntil(tester, () => controller.stage != VaultStage.loading);
      await idle(tester, rounds: 4);
      await tester.pumpAndSettle();

      // Онбординг: форма создания хранилища.
      expect(find.text('Создайте хранилище'), findsOneWidget);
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

      // Ключ восстановления показан один раз и должен быть подтверждён.
      expect(controller.stage, VaultStage.unlocked);
      expect(controller.onboardingRecoveryKey, isNotNull);
      expect(controller.onboardingRecoveryKey!.split(' ').length, 24);
      expect(find.text('Ключ восстановления'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);

      final continueBtn = find.widgetWithText(
        FilledButton,
        'Хранилище создано — перейти в приложение',
      );
      expect(
        tester.widget<FilledButton>(continueBtn).onPressed,
        isNull,
        reason: 'кнопка недоступна, пока ключ не сохранён',
      );

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(tester.widget<FilledButton>(continueBtn).onPressed, isNotNull);
      await tester.tap(continueBtn);
      await idle(tester);

      // Оболочка приложения: обзор и навигация.
      expect(controller.onboardingRecoveryKey, isNull);
      expect(find.text('Обзор'), findsWidgets);
      expect(find.text('Структура сроков'), findsOneWidget);
      expect(find.text('Реестр'), findsWidgets);

      // Переход в реестр через боковую панель.
      await tester.tap(find.text('Реестр').first);
      await idle(tester);
      expect(find.textContaining('Реестр'), findsWidgets);

      // Переход в настройки: экран настроек открывается и реально отрисован.
      await tester.tap(find.text('Настройки').first);
      await idle(tester);
      expect(find.text('Тема оформления'), findsOneWidget);
      expect(find.text('Резервные копии'), findsWidgets);

      // Переключение темы сохраняется в настройках контроллера.
      await tester.tap(find.text('Тёмная'));
      await settle(tester, controller);
      await idle(tester, rounds: 4);
      expect(controller.settings.themeMode, 'dark');

      // Appearance Studio: акцент и плотность применяются и сохраняются.
      await tester.ensureVisible(find.text('Изумруд'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Изумруд'));
      await settle(tester, controller);
      await idle(tester, rounds: 4);
      expect(controller.settings.themeAccent, 'emerald');

      await tester.ensureVisible(find.text('Компактная'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Компактная'));
      await settle(tester, controller);
      await idle(tester, rounds: 4);
      expect(controller.settings.themeDensity, 'compact');

      // F1 открывает встроенную справку с горячими клавишами.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f1);
      await idle(tester);
      expect(find.text('Горячие клавиши и ускорители'), findsOneWidget);

      // Блокировка из интерфейса: кнопка «Заблокировать» в боковой панели.
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Заблокировать').first,
      );
      await idle(tester, rounds: 10);
      expect(controller.stage, VaultStage.locked);
      expect(find.text('Хранилище заблокировано'), findsOneWidget);
    },
  );
}
