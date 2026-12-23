import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/features/registry/import_wizard.dart';
import 'package:docradar/features/reports/ics_exporter.dart';
import 'package:docradar/features/reports/xlsx_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final rows = <ReportDocumentRow>[
    ReportDocumentRow(
      title: 'Загранпаспорт',
      docType: 'standard',
      status: TrafficStatus.warning,
      docNumber: '75 1234567',
      issueDate: DateTime(2024, 5, 6),
      dueDate: DateTime(2026, 5, 6),
      ownerName: 'Иванов Иван',
      issuer: 'МВД России',
      category: 'Документы',
      estimatedCost: 5000,
      tags: 'семья, поездки',
      notes: 'Проверить срок',
      daysLeft: 45,
    ),
    ReportDocumentRow(
      title: 'Предписание ГИТ',
      docType: 'prescription',
      status: TrafficStatus.critical,
      docNumber: '77-А',
      issueDate: DateTime(2026, 3, 1),
      dueDate: DateTime(2026, 3, 20),
      issuer: 'ГИТ',
      daysLeft: 3,
    ),
    const ReportDocumentRow(
      title: 'Без срока',
      docType: 'standard',
      status: TrafficStatus.ok,
    ),
  ];

  group('XlsxExporter', () {
    test('produces a valid OOXML zip with two worksheets and summary', () {
      final bytes = XlsxExporter.buildDocumentsWorkbook(
        rows,
        generatedAt: DateTime(2026, 3, 10),
      );
      expect(bytes.length, greaterThan(1000));
      // ZIP local file header signature.
      expect(bytes.sublist(0, 2), [0x50, 0x4B]);

      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toList();
      expect(names, contains('xl/workbook.xml'));
      expect(names, contains('xl/styles.xml'));
      expect(names.where((n) => n.startsWith('xl/worksheets/sheet')).length, 2);

      final shared = archive.files
          .where((f) => f.name == 'xl/sharedStrings.xml')
          .toList();
      final sharedXml = shared.isEmpty
          ? ''
          : utf8.decode(shared.first.content as List<int>);
      final sheet1 = utf8.decode(
        archive.files
                .firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml')
                .content
            as List<int>,
      );
      final combined = sharedXml + sheet1;
      expect(combined, contains('Загранпаспорт'));
      expect(combined, contains('Предписание ГИТ'));
      final workbook = utf8.decode(
        archive.files.firstWhere((f) => f.name == 'xl/workbook.xml').content
            as List<int>,
      );
      expect(workbook, contains('Сводка'));
    });

    test('empty document list still yields a readable workbook', () {
      final bytes = XlsxExporter.buildDocumentsWorkbook(
        const [],
        generatedAt: DateTime(2026, 3, 10),
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(archive.files.any((f) => f.name == 'xl/workbook.xml'), isTrue);
    });

    test('keeps currencies separate in the registry and summary', () {
      final mixed = [
        ...rows,
        const ReportDocumentRow(
          title: 'Контракт USD',
          docType: 'contract',
          status: TrafficStatus.ok,
          estimatedCost: 1000,
          currency: 'USD',
        ),
        const ReportDocumentRow(
          title: 'Контракт RUB',
          docType: 'contract',
          status: TrafficStatus.ok,
          estimatedCost: 5000,
          currency: 'RUB',
        ),
      ];
      final bytes = XlsxExporter.buildDocumentsWorkbook(
        mixed,
        generatedAt: DateTime(2026, 3, 10),
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      String read(String name) {
        final f = archive.files.where((e) => e.name == name).toList();
        return f.isEmpty ? '' : utf8.decode(f.first.content as List<int>);
      }

      final text =
          read('xl/sharedStrings.xml') +
          read('xl/worksheets/sheet1.xml') +
          read('xl/worksheets/sheet2.xml');
      expect(text, contains('Валюта'));
      expect(text, contains('USD'));
      expect(text, contains('5 000 ₽ + 1 000 \$'));
      expect(XlsxExporter.formatCurrencyTotals(const {}), '—');
      expect(XlsxExporter.formatCurrencyTotals(const {'EUR': 250}), '250 €');
    });
  });

  group('ImportWizardParser', () {
    test('reads back its own XLSX export (round-trip)', () {
      // Enough rows so the "Документы" sheet (not the shorter "Сводка") wins
      // the most-populated-sheet selection.
      final many = [
        for (var i = 0; i < 12; i++)
          ReportDocumentRow(
            title: i == 0 ? 'Загранпаспорт' : 'Документ №$i',
            docType: 'standard',
            status: TrafficStatus.warning,
            docNumber: '75 12345$i',
            issueDate: DateTime(2024, 5, 6),
            dueDate: DateTime(2026, 5, 6),
            ownerName: 'Иванов Иван',
          ),
        rows[1],
      ];
      final bytes = XlsxExporter.buildDocumentsWorkbook(
        many,
        generatedAt: DateTime(2026, 3, 10),
      );
      final table = ImportWizardParser.parseBytes(bytes, 'report.xlsx');
      expect(table.sheetName, isNotEmpty);
      expect(table.headers, contains('Название'));
      expect(table.rows.length, greaterThanOrEqualTo(12));
      final titles = table.rows.map((r) => r.join('|')).join('\n');
      expect(titles, contains('Загранпаспорт'));
      expect(titles, contains('Предписание ГИТ'));

      final mapping = ImportWizardParser.autoMap(table.headers);
      expect(mapping['title'], 'Название');
      expect(mapping['doc_type'], 'Тип');
      expect(mapping['doc_number'], '№ документа');
      expect(mapping['issue_date'], 'Дата выдачи');
      expect(mapping['due_date'], 'Срок до');
      expect(mapping['owner_name'], 'Владелец');
      final preview = ImportWizardParser.buildPreview(table, mapping);
      expect(preview.validCount, greaterThanOrEqualTo(12));
      expect(preview.rows.first.data['title'], 'Загранпаспорт');
      expect(preview.rows.first.issueDate, DateTime(2024, 5, 6));
    });

    test('parses CSV with BOM, quoted fields and semicolons', () {
      final csv =
          '\uFEFFНазвание;Тип;Номер документа;Дата выдачи;Срок до;Владелец\n'
          'Загранпаспорт;стандартный;75 1234567;06.05.2024;06.05.2026;"Иванов; Иван"\n'
          'Предписание;предписание;77-А;01.03.2026;20.03.2026;Петров\n';
      final table = ImportWizardParser.parseBytes(
        Uint8List.fromList(utf8.encode(csv)),
        'registry.csv',
      );
      expect(table.headers, contains('Название'));
      // Parser normalises UTF-8 BOM away.
      expect(table.headers.first, isNot(startsWith('\uFEFF')));
      expect(table.rows.length, 2);
      expect(table.rows[0][0], 'Загранпаспорт');

      final mapping = ImportWizardParser.autoMap(table.headers);
      expect(mapping['title'], 'Название');
      expect(mapping['doc_number'], 'Номер документа');
      expect(mapping['issue_date'], 'Дата выдачи');
      expect(mapping['due_date'], 'Срок до');
      expect(mapping['owner_name'], 'Владелец');

      final preview = ImportWizardParser.buildPreview(table, mapping);
      expect(preview.rows.length, 2);
      expect(preview.validCount, 2);
      expect(preview.errorCount, 0);
      expect(preview.rows[0].issueDate, DateTime(2024, 5, 6));
      expect(preview.rows[0].dueDate, DateTime(2026, 5, 6));
      expect(preview.rows[1].data['doc_type'], 'prescription');
    });

    test('preview flags missing titles, bad dates and due-before-issue', () {
      final table = ImportWizardParser.parseCsv(
        'Название,Срок до\n,10.10.2026\nДоговор,не-дата\nДоговор 2,01.01.2020\n',
      );
      // Note: comma is not the parser's delimiter; build the table manually to
      // stay independent of CSV dialect heuristics.
      final manual = ImportTable(
        headers: const ['Название', 'Срок до', 'Дата выдачи'],
        rows: const [
          ['', '10.10.2026', ''],
          ['Договор', 'не-дата', ''],
          ['Договор 2', '01.01.2020', '01.02.2020'],
        ],
      );
      final preview = ImportWizardParser.buildPreview(manual, const {
        'title': 'Название',
        'due_date': 'Срок до',
        'issue_date': 'Дата выдачи',
      });
      expect(preview.rows[0].hasErrors, isTrue);
      expect(preview.rows[1].hasErrors, isTrue);
      expect(preview.rows[2].hasErrors, isTrue);
      expect(preview.validCount, 0);
      expect(table.rows.isNotEmpty, isTrue);
    });
  });

  group('IcsExporter', () {
    test('emits VEVENT for rows with due date and VALARM reminder', () {
      final ics = IcsExporter.build(
        rows,
        generatedAt: DateTime.utc(2026, 3, 10, 9, 30, 0),
        reminderDaysBefore: 3,
      );
      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('VERSION:2.0'));
      expect(ics, contains('END:VCALENDAR'));
      expect(ics, contains('BEGIN:VEVENT'));
      expect(ics, contains('DTSTART;VALUE=DATE:20260506'));
      expect(ics, contains('DTSTART;VALUE=DATE:20260320'));
      expect(ics, contains('BEGIN:VALARM'));
      expect(ics, contains('TRIGGER:-P3D'));
      // Document without a deadline must not produce an event.
      expect(ics, isNot(contains('Без срока')));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 2);
      expect(ics.replaceAll('\r\n', '\n').contains('\n'), isTrue);
    });

    test('line endings are CRLF and content is UTF-8 friendly', () {
      final ics = IcsExporter.build(
        rows,
        generatedAt: DateTime.utc(2026, 3, 10),
      );
      expect(ics, contains('\r\n'));
      expect(ics, contains('Загранпаспорт'));
    });
  });
}
