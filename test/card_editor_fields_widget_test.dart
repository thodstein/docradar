import 'dart:convert';
import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/ui/widgets/document_card_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_card_editor_');
  });

  tearDown(() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        if (!root.existsSync()) return;
        root.deleteSync(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
  });

  testWidgets('card editor shows and saves new OCR requisites and currency', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppController controller;
    await tester.runAsync(() async {
      controller = newTestController(root);
      await controller.init();
      await controller.createVault('Correct-Horse-9');
      controller.acknowledgeRecoveryKey();
    });
    addTearDown(controller.dispose);

    late DocumentView view;
    await tester.runAsync(() async {
      final doc = await controller.repo.createDocument(
        const DocumentDraft(
          title: 'Договор поставки',
          docType: 'contract',
          docNumber: '15-А/2026',
          issuer: 'ООО «Ромашка»',
          estimatedCost: 1234567.89,
          currency: 'RUB',
          customFields: {
            'counterparty': 'АО «Вектор»',
            'address': 'г. Владивосток, ул. Светланская, д. 10',
            'phone': '+7 (423) 222-33-44',
            'email': 'info@romashka.ru',
            'vehicle_model': 'Toyota Camry',
            'policy_number': 'XXX № 1234567890',
            'case_number': '2-1234/2026',
            'cadastral_number': '25:28:050049:123',
            'signatory': 'Иванов И.И.',
          },
        ),
      );
      view = doc;
    });

    await tester.pumpWidget(
      AppScope(
        controller: controller,
        child: MaterialApp(
          theme: DocRadarTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(child: DocumentCardEditor(view: view)),
          ),
        ),
      ),
    );
    await tester.pump();

    // Contract type is a first-class card type and requisites stay visible.
    expect(find.text('Договор / контракт'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Контрагент'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Адрес'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Телефон'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'E-mail'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Марка / модель ТС'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Полис'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Подписант'), findsOneWidget);
    expect(find.text('RUB — ₽'), findsOneWidget);
    final phoneField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Телефон'),
    );
    expect(phoneField.controller!.text, '+7 (423) 222-33-44');
    final emailField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'E-mail'),
    );
    expect(emailField.controller!.text, 'info@romashka.ru');
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Телефон'),
      '+7 (495) 000-11-22',
    );
    final save = find.text('Сохранить карточку');
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await tester.pump();
    Map<String, dynamic>? saved;
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      final latest = await tester.runAsync(
        () => controller.repo.loadView(view.id),
      );
      if (latest == null) continue;
      final cf =
          jsonDecode(latest.doc.customFieldsJson) as Map<String, dynamic>;
      if (cf['phone'] == '+7 (495) 000-11-22') {
        saved = cf;
        break;
      }
    }
    expect(saved, isNotNull);
    expect(saved!['phone'], '+7 (495) 000-11-22');
    expect(saved['email'], 'info@romashka.ru');
    expect(saved['counterparty'], 'АО «Вектор»');
    expect(saved['signatory'], 'Иванов И.И.');
    final stored = await tester.runAsync(
      () => controller.repo.loadView(view.id),
    );
    expect(stored!.doc.docType, 'contract');
    expect(stored.doc.estimatedCost, closeTo(1234567.89, 0.001));
    expect(stored.doc.currency, 'RUB');
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      try {
        await controller.db?.close();
      } catch (_) {}
      controller.vault.lock();
    });
  });
}
