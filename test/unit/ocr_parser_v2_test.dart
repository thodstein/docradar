import 'dart:convert';
import 'dart:io';

import 'package:docradar/core/calendar/workday_calculator.dart';
import 'package:docradar/core/ocr/ocr_field_parser.dart';
import 'package:docradar/core/utils/dr_date.dart';
import 'package:docradar/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('OcrFieldParser v2 requisites', () {
    final parser = OcrFieldParser(calendar: WorkdayCalculator.empty());
    final today = DateTime(2026, 3, 1);

    test(
      'extracts contract money, VAT, counterparties, period and contacts',
      () {
        const text = '''
ДОГОВОР ПОСТАВКИ № 15-А/2026
г. Владивосток                              12.02.2026

Поставщик: ООО «Ромашка», ИНН 7707083893, КПП 770701001
Покупатель: АО «Вектор», ИНН 500100732259
Адрес: 690000, Приморский край, г. Владивосток, ул. Светланская, д. 10
Тел.: +7 (423) 222-33-44, e-mail: INFO@ROMASHKA.RU

Цена договора составляет 1 234 567,89 руб., в том числе НДС 20% — 205 761,32 руб.
Срок поставки: с 01.03.2026 по 31.12.2026.
Итого: 1 234 567,89 руб.
Директор Иванов И.И.
''';
        final s = parser.parse(text, today: today);
        expect(s.suggestedTemplateId, 'tpl_contract');
        expect(s.docNumber, '15-А/2026');
        expect(s.issueDate, DateTime(2026, 2, 12));
        expect(s.amount, closeTo(1234567.89, 0.001));
        expect(s.currency, 'RUB');
        expect(s.vatRate, 20);
        expect(s.vatAmount, closeTo(205761.32, 0.001));
        expect(s.counterparty, contains('Ромашка'));
        expect(s.address, contains('Светланская'));
        expect(s.phone, '+7 (423) 222-33-44');
        expect(s.email, 'info@romashka.ru');
        expect(s.periodStart, DateTime(2026, 3, 1));
        expect(s.periodEnd, DateTime(2026, 12, 31));
        expect(s.signatory, 'Иванов И.И.');
        expect(s.inn, '7707083893');
        expect(s.kpp, '770701001');
        final fields = s.chips.map((c) => c.field).toSet();
        expect(
          fields,
          containsAll([
            'estimated_cost',
            'vat_rate',
            'vat_amount',
            'counterparty',
            'address',
            'phone',
            'email',
            'period',
            'signatory',
          ]),
        );
        final amountChip = s.chips.firstWhere(
          (c) => c.field == 'estimated_cost',
        );
        expect(amountChip.displayValue, '1 234 567,89 ₽');
      },
    );

    test('parses foreign currency, amount words token and vat 10%', () {
      const text = '''
Контракт № 7
Стоимость: \$1,250.00 (USD)
НДС 10% — 125,00 \$ 
''';
      final s = parser.parse(text, today: today);
      expect(s.docNumber, '7');
      expect(s.amount, 1250.0);
      expect(s.currency, 'USD');
      expect(s.vatRate, 10);
      expect(s.vatAmount, 125.0);
    });

    test('recognizes policy, vehicle model, cadastral and case numbers', () {
      const text = '''
СТРАХОВОЙ ПОЛИС ОСАГО серия XXX № 1234567890
Страховщик: СПАО «Ингосстрах», тел. 8 495 956-55-55
Транспортное средство: Марка и модель ТС: Toyota Camry
VIN: XTA210990Y2766389
Госномер: А123ВС77
Кадастровый номер: 25:28:050049:123
Адрес объекта: г. Владивосток, ул. Луговая, д. 5
Материал № 2-1234/2026
Судья Петров П.П.
''';
      final s = parser.parse(text, today: today);
      expect(s.policyNumber, 'XXX № 1234567890');
      expect(s.counterparty, contains('Ингосстрах'));
      expect(s.phone, '+7 (495) 956-55-55');
      expect(s.vehicleModel?.toLowerCase(), contains('toyota camry'));
      expect(s.cadastralNumber, '25:28:050049:123');
      expect(s.caseNumber, '2-1234/2026');
      expect(s.address, contains('Луговая'));
    });

    test('detects unknown document heading and issuer from header line', () {
      const text = '''
УПРАВЛЕНИЕ МВД РОССИИ ПО Г. ВЛАДИВОСТОКУ
АКТ ОСМОТРА ПОМЕЩЕНИЯ
г. Владивосток                              05.02.2026

Настоящим сообщаем, что комиссия провела осмотр.
''';
      final s = parser.parse(text, today: today);
      expect(s.issuer, contains('УПРАВЛЕНИЕ МВД'));
      expect(s.title, 'АКТ ОСМОТРА ПОМЕЩЕНИЯ');
      expect(s.issueDate, DateTime(2026, 2, 5));
    });

    test(
      'extracts citizen owner and relative date from citizen application',
      () {
        const text = '''
ЗАЯВЛЕНИЕ
Прошу рассмотреть обращение гражданина Сидорова Анна Петровна.
Ответить в течение 30 календарных дней с даты регистрации.
''';
        final s = parser.parse(text, today: today);
        expect(s.ownerName, contains('Сидорова'));
        expect(s.calendarDaysCount, 30);
        expect(s.deadlineMode, 'calendar');
      },
    );

    test('glues spaced OCR digits, respects г.р. and template priorities', () {
      const text = '''
ДОГОВОР АРЕНДЫ № 5
Арендодатель: ООО «Ромашка», ИНН 7707 083 893, КПП 770701001
ИНН 7707 083 893
ОГРН 1 027 700 132 195
БИК 044 525 225
Расчётный счёт 407 028 109 000 000 123 45
Дата рождения: 12.03.1990 г.р.
''';
      final s = parser.parse(text, today: today);
      expect(s.inn, '7707083893');
      expect(s.ogrn, '1027700132195');
      expect(s.bik, '044525225');
      expect(s.bankAccount, '40702810900000012345');
      expect(s.birthDate, DateTime(1990, 3, 12));
      expect(s.issuer, contains('Ромашка'));
      expect(s.counterparty, contains('Ромашка'));
      expect(s.suggestedTemplateId, 'tpl_contract');

      final verification = parser.parse(
        'УДОСТОВЕРЕНИЕ О ПОВЕРКЕ № 123\nСредство измерений: манометр',
        today: today,
      );
      expect(verification.suggestedTemplateId, 'tpl_verification');
      expect(verification.suggestedCategory, 'Поверки и ТО');
      expect(verification.chips.map((c) => c.field), contains('category'));

      final otb = parser.parse(
        'ПАСПОРТ ОТБ № 77\nТранспортное средство: автобус',
        today: today,
      );
      expect(otb.suggestedTemplateId, isNot('tpl_passport'));
    });

    test('filterFields accepts only selected OCR suggestions', () {
      final s = parser.parse(
        'ДОГОВОР № 7\nЦена: 2 500,50 руб.\nТел. +7 (423) 222-33-44\nИНН 7707083893',
        today: today,
      );
      final onlyMoney = s.filterFields({'estimated_cost'});
      expect(onlyMoney.amount, 2500.5);
      expect(onlyMoney.currency, 'RUB');
      expect(onlyMoney.phone, isNull);
      expect(onlyMoney.inn, isNull);
      expect(onlyMoney.chips.map((c) => c.field), ['estimated_cost']);
      final onlyPhone = s.filterFields({'phone', 'title'});
      expect(onlyPhone.phone, '+7 (423) 222-33-44');
      expect(onlyPhone.amount, isNull);
      expect(onlyPhone.chips.map((c) => c.field), contains('phone'));
      expect(onlyPhone.chips.map((c) => c.field), isNot(contains('inn')));
    });

    test('money parsing handles VAT wording, main totals and rejects malformed values', () {
      expect(
        OcrFieldParser.parseAmount('1 234 567,89'),
        closeTo(1234567.89, 1e-9),
      );
      expect(
        OcrFieldParser.parseAmount('1,234,567.89'),
        closeTo(1234567.89, 1e-9),
      );
      expect(OcrFieldParser.parseAmount('100.000'), 100000.0);
      expect(OcrFieldParser.parseAmount('0.500'), 0.5);
      expect(OcrFieldParser.parseAmount('12,50'), 12.5);
      expect(OcrFieldParser.parseAmount(''), isNull);
      expect(OcrFieldParser.parseAmount('abc'), isNull);
      expect(OcrFieldParser.parseAmount('999999999999999999'), isNull);
      expect(OcrFieldParser.formatMoney(2500, 'RUB'), '2 500 ₽');
      expect(OcrFieldParser.formatMoney(1250.5, 'USD'), r'1 250,50 $');
      expect(OcrFieldParser.formatMoney(99.99, 'EUR'), '99,99 €');
    });

    test('parses VAT wording, USD and guards header dates', () {
      final withVat = parser.parse(
        'Цена с НДС 120 000 руб.\nСтоимость без НДС 100 000 руб.',
        today: today,
      );
      expect(withVat.amount, 120000.0);
      expect(withVat.currency, 'RUB');
      final separateVat = parser.parse(
        'Цена: 100 000 руб.\nНДС 20%. Итого 120 000 руб.',
        today: today,
      );
      expect(separateVat.amount, 100000.0);
      expect(separateVat.vatRate, 20);
      expect(separateVat.vatAmount, isNull);
      final usd = parser.parse(
        'Цена: \$1,250.00 (USD)\nНДС 10% — 125,00 \$',
        today: today,
      );
      expect(usd.amount, 1250.0);
      expect(usd.currency, 'USD');
      expect(usd.vatAmount, 125.0);
      expect(
        usd.chips.firstWhere((c) => c.field == 'vat_amount').displayValue,
        contains(r'$'),
      );
      expect(parser.parse('ИНН 7707 083 893 1', today: today).inn, isNull);
      final birthHeader = parser.parse(
        'Иванов Иван Иванович\n12.05.1990 г.р.\nЗаявление',
        today: today,
      );
      expect(birthHeader.birthDate, DateTime(1990, 5, 12));
      expect(birthHeader.issueDate, isNull);
      expect(
        parser
            .parse('Дата рождения: 01/02/1990\nИНН 7707083893', today: today)
            .title,
        isNull,
      );
      expect(
        parser.parse('Дата: 12.02.2026\nТекст', today: today).issueDate,
        DateTime(2026, 2, 12),
      );
      expect(OcrFieldParser.formatMoney(1234.5, 'USD'), r'1 234,50 $');
      expect(
        parser.parse('ДОГОВОР № 5', today: today).chips.map((c) => c.field),
        contains('doc_type'),
      );
    });

    test('does not treat dates or percentages as money', () {
      final s = parser.parse(
        'Дата 12.02.2026. НДС 20%. Срок ответа 10 дней.',
        today: today,
      );
      expect(s.amount, isNull);
      expect(s.vatRate, 20);
      expect(s.vatAmount, isNull);
    });
  });

  group('OCR suggestions applied to document card', () {
    test(
      'fills amount, currency and new requisites without overwriting user data',
      () async {
        final root = Directory.systemTemp.createTempSync('docradar_ocr_v2_');
        addTearDown(() {
          try {
            if (root.existsSync()) root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final controller = newTestController(root);
        await controller.init();
        await controller.createVault('Correct-Horse-9');
        controller.acknowledgeRecoveryKey();
        addTearDown(() async {
          try {
            if (controller.isUnlocked) await controller.lock();
          } catch (_) {}
          controller.dispose();
        });
        final parser = OcrFieldParser(calendar: WorkdayCalculator.empty());
        final text = '''
ДОГОВОР ПОСТАВКИ № 15-А/2026 от 12.02.2026
Поставщик: ООО «Ромашка»
Покупатель: АО «Вектор»
Адрес: 690000, г. Владивосток, ул. Светланская, д. 10
Тел.: +7 (423) 222-33-44, e-mail: INFO@ROMASHKA.RU
Цена договора составляет 1 234 567,89 руб., в том числе НДС 20% — 205 761,32 руб.
Срок поставки: с 01.03.2026 по 31.12.2026.
Директор Иванов И.И.
''';
        final suggestions = parser.parse(text, today: DateTime(2026, 3, 1));
        final doc = await controller.repo.createDocument(
          const DocumentDraft(title: 'scan_001.pdf'),
        );
        await controller.applyOcrSuggestions(doc.id, suggestions);
        final view = (await controller.repo.loadView(doc.id))!;
        expect(view.doc.docNumber, '15-А/2026');
        expect(msToDate(view.doc.issueDate), DateTime(2026, 2, 12));
        expect(view.doc.estimatedCost, closeTo(1234567.89, 0.001));
        expect(view.doc.currency, 'RUB');
        expect(view.doc.title, isNot('scan_001.pdf'));
        final cf =
            jsonDecode(view.doc.customFieldsJson) as Map<String, dynamic>;
        expect(cf['counterparty'], contains('Ромашка'));
        expect(cf['address'], contains('Светланская'));
        expect(cf['phone'], '+7 (423) 222-33-44');
        expect(cf['email'], 'info@romashka.ru');
        expect(cf['vat_rate'], '20%');
        expect(cf['vat_amount'], contains('205 761,32'));
        expect(cf['period_start'], '01.03.2026');
        expect(cf['period_end'], '31.12.2026');
        expect(cf['signatory'], 'Иванов И.И.');

        // Operator edits are never overwritten by a later OCR pass.
        await controller.repo.updateDocument(
          doc.id,
          controller.repo
              .draftFromView(view)
              .copyWith(
                docNumber: 'USER-1',
                estimatedCost: 999.0,
                currency: 'USD',
              ),
        );
        final second = parser.parse(
          'ДОГОВОР № 99\nЦена: 500 руб.\nТел. +7 (495) 111-22-33',
          today: DateTime(2026, 3, 1),
        );
        await controller.applyOcrSuggestions(doc.id, second);
        final after = (await controller.repo.loadView(doc.id))!;
        expect(after.doc.docNumber, 'USER-1');
        expect(after.doc.estimatedCost, 999.0);
        expect(after.doc.currency, 'USD');
        final cf2 =
            jsonDecode(after.doc.customFieldsJson) as Map<String, dynamic>;
        expect(cf2['phone'], '+7 (423) 222-33-44');
      },
    );
  });
}
