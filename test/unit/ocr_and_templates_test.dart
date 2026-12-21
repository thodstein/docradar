import 'package:docradar/core/calendar/workday_calculator.dart';
import 'package:docradar/core/ocr/deduplicator.dart';
import 'package:docradar/core/ocr/ocr_field_parser.dart';
import 'package:docradar/core/ocr/ocr_quality.dart';
import 'package:docradar/core/templates/template_defaults.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OcrFieldParser', () {
    final parser = OcrFieldParser(calendar: WorkdayCalculator.empty());

    test('extracts issue date, due date, number and owner from passport-like text', () {
      const text = '''
ПАСПОРТ ГРАЖДАНИНА РОССИЙСКОЙ ФЕДЕРАЦИИ
Выдан: ГУ МВД России по г. Москве
Дата выдачи: 15.03.2020
Действителен до: 15.03.2030
Серия 45 12 №123456
Владелец: Иванов Иван Иванович
''';
      final s = parser.parse(text, today: DateTime(2026, 3, 1));
      expect(s.isEmpty, isFalse);
      expect(s.issueDate, DateTime(2020, 3, 15));
      expect(s.dueDate, DateTime(2030, 3, 15));
      expect(s.docNumber, isNotNull);
      expect(s.docNumber, contains('123456'));
      expect(s.ownerName, isNotNull);
      expect(s.ownerName, contains('Иванов'));
      expect(s.chips, isNotEmpty);
    });

    test('extracts relative workday deadline', () {
      const text = '''
ПРЕДПИСАНИЕ №77-А
Выдано: 02.03.2026
Исполнить в течение 10 рабочих дней
''';
      final s = parser.parse(text, today: DateTime(2026, 3, 1));
      expect(s.workdaysCount, 10);
      expect(s.deadlineMode, 'workdays');
    });

    test('extracts relative calendar deadline', () {
      const text = '''
Уведомление №12
Получено: 01.03.2026
Ответить в течение 30 календарных дней
''';
      final s = parser.parse(text, today: DateTime(2026, 3, 1));
      expect(s.calendarDaysCount, 30);
      expect(s.deadlineMode, 'calendar');
    });

    test('extracts INN and OGRN', () {
      const text = '''
ООО «Ромашка»
ИНН 7707083893
ОГРН 1027700132195
''';
      final s = parser.parse(text, today: DateTime(2026, 3, 1));
      expect(s.inn, '7707083893');
      expect(s.ogrn, '1027700132195');
    });

    test('extracts vehicle plate and VIN', () {
      const text = '''
СТС 99 12 №345678
Госномер: А123ВС77
VIN: XTA210990Y2766389
''';
      final s = parser.parse(text, today: DateTime(2026, 3, 1));
      expect(s.vehiclePlate, isNotNull);
      expect(s.vin, 'XTA210990Y2766389');
    });

    test('empty and gibberish text produce no chips', () {
      expect(parser.parse('', today: DateTime(2026, 3, 1)).isEmpty, isTrue);
      expect(parser.parse('   \n\t  ', today: DateTime(2026, 3, 1)).isEmpty, isTrue);
      expect(parser.parse('12345', today: DateTime(2026, 3, 1)).isEmpty, isTrue);
    });

    test('rejects impossible dates instead of inventing values', () {
      final s = parser.parse('Дата выдачи: 45.99.2020\nДействителен до: 31.02.2030', today: DateTime(2026, 3, 1));
      expect(s.issueDate, isNull);
      expect(s.dueDate, isNull);
    });
  });

  group('Deduplicator', () {
    test('normalizes document numbers', () {
      expect(Deduplicator.normalizeDocNumber(' 77-А № 123/45 '), '77а12345');
      expect(Deduplicator.normalizeDocNumber(null), '');
      expect(Deduplicator.logicalKey('', DateTime(2026, 1, 1)), isNull);
      expect(Deduplicator.logicalKey(' 77-А ', DateTime(2026, 3, 2)), '77а|2026-03-02');
      expect(Deduplicator.logicalKey('77-А', null), '77а|');
    });

    test('exact duplicate message points to the original title', () {
      expect(Deduplicator.exactDuplicateMessage('Паспорт'), contains('Паспорт'));
    });
  });

  group('OcrQualityEvaluator', () {
    const evaluator = OcrQualityEvaluator();

    test('empty text and gibberish are flagged as low quality', () {
      final empty = evaluator.evaluate(text: '   ');
      expect(empty.isLow, isTrue);
      expect(empty.score, 0);
      final gibberish = evaluator.evaluate(text: r'### @@@ $$$ %%% 12345', meanConfidence: 20, imageWidth: 300, imageHeight: 300);
      expect(gibberish.isLow, isTrue);
      expect(gibberish.reason, isNotNull);
    });

    test('dense meaningful text with good confidence scores high', () {
      const goodText = '''
ПРЕДПИСАНИЕ № 77-А
Государственная инспекция труда выдала предписание обществу с ограниченной ответственностью
«Ромашка» об устранении нарушений трудового законодательства.
Выдано: 02.03.2026. Срок исполнения: 15.04.2026. Ответственный: Иванов И.И.
Необходимо предоставить документы, подтверждающие устранение нарушений: приказы, табели учёта
рабочего времени, трудовые договоры, локальные нормативные акты, платёжные поручения.
Виновные лица привлечены к дисциплинарной ответственности. Копия предписания направлена
в прокуратуру и государственную инспекцию труда для контроля исполнения.
''';
      final good = evaluator.evaluate(text: goodText, meanConfidence: 92, imageWidth: 2480, imageHeight: 3508);
      expect(good.isLow, isFalse);
      expect(good.score, greaterThanOrEqualTo(60));
    });

    test('text layer gets a high score without OCR confidence or image size', () {
      final r = evaluator.evaluate(
        text: 'Договор аренды помещения № 15 от 01.02.2026. Срок действия до 31.12.2026. Арендодатель: ООО Ромашка. Арендатор: Петров Пётр Петрович.',
        textLayer: true,
      );
      expect(r.isLow, isFalse);
    });
  });

  group('DefaultTemplates', () {
    test('bundled fallback contains 12 valid templates with unique ids', () {
      final fallback = DefaultTemplates.fallback;
      expect(fallback.length, 12);
      expect(fallback.map((t) => t.id).toSet().length, 12);
      expect(fallback.every((t) => t.name.isNotEmpty && t.defaultBufferDays.isNotEmpty), isTrue);
    });
  });
}
