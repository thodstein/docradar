import 'package:docradar/core/calendar/financial_calendar.dart';
import 'package:docradar/core/documents/ocr_diff.dart';
import 'package:flutter_test/flutter_test.dart';

String _oldFromSegments(List<OcrDiffSegment> segments) => segments
    .where((segment) => segment.kind != OcrDiffKind.added)
    .map((segment) => segment.text)
    .join();

String _newFromSegments(List<OcrDiffSegment> segments) => segments
    .where((segment) => segment.kind != OcrDiffKind.removed)
    .map((segment) => segment.text)
    .join();

String _joinKind(List<OcrDiffSegment> segments, OcrDiffKind kind) => segments
    .where((segment) => segment.kind == kind)
    .map((segment) => segment.text)
    .join();

FinancialCalendarInput _doc({
  required String id,
  required DateTime due,
  String? title,
  String category = 'cat',
  double? amount = 1000,
  String? currency = 'RUB',
  bool deleted = false,
  bool archived = false,
  bool done = false,
}) => FinancialCalendarInput(
  documentId: id,
  title: title ?? id,
  category: category,
  dueDate: due,
  costAmount: amount,
  costCurrency: currency,
  isDeleted: deleted,
  isArchived: archived,
  isDone: done,
);

void main() {
  group('E4 OcrDiff', () {
    test('identical texts produce a single unchanged segment', () {
      const text = 'Договор № 1\nДата: 01.01.2026';
      final segments = OcrDiff.diff(text, text);
      expect(segments, hasLength(1));
      expect(segments.single.kind, OcrDiffKind.unchanged);
      expect(segments.single.text, text);
      expect(_oldFromSegments(segments), text);
      expect(_newFromSegments(segments), text);
      expect(OcrDiff.similarity(text, text), 1.0);
    });

    test('inserting a word marks only the added fragment', () {
      final segments = OcrDiff.diff('hello world', 'hello brave world');
      expect(_oldFromSegments(segments), 'hello world');
      expect(_newFromSegments(segments), 'hello brave world');
      expect(_joinKind(segments, OcrDiffKind.added), 'brave ');
      expect(_joinKind(segments, OcrDiffKind.removed), isEmpty);
      expect(_joinKind(segments, OcrDiffKind.unchanged), 'hello world');
    });

    test('removing a word marks only the removed fragment', () {
      final segments = OcrDiff.diff('hello brave world', 'hello world');
      expect(_oldFromSegments(segments), 'hello brave world');
      expect(_newFromSegments(segments), 'hello world');
      expect(_joinKind(segments, OcrDiffKind.removed), 'brave ');
      expect(_joinKind(segments, OcrDiffKind.added), isEmpty);
      expect(_joinKind(segments, OcrDiffKind.unchanged), 'hello world');
    });

    test(
      'inserting and deleting a whole line keeps surrounding lines intact',
      () {
        final inserted = OcrDiff.diff(
          'первая строка\nтретья строка',
          'первая строка\nвторая строка\nтретья строка',
        );
        expect(_oldFromSegments(inserted), 'первая строка\nтретья строка');
        expect(
          _newFromSegments(inserted),
          'первая строка\nвторая строка\nтретья строка',
        );
        expect(inserted.map((segment) => segment.kind).toList(), [
          OcrDiffKind.unchanged,
          OcrDiffKind.added,
          OcrDiffKind.unchanged,
        ]);
        expect(inserted[1].text, 'вторая строка\n');

        final deleted = OcrDiff.diff(
          'первая строка\nвторая строка\nтретья строка',
          'первая строка\nтретья строка',
        );
        expect(
          _oldFromSegments(deleted),
          'первая строка\nвторая строка\nтретья строка',
        );
        expect(_newFromSegments(deleted), 'первая строка\nтретья строка');
        expect(deleted.map((segment) => segment.kind).toList(), [
          OcrDiffKind.unchanged,
          OcrDiffKind.removed,
          OcrDiffKind.unchanged,
        ]);
        expect(deleted[1].text, 'вторая строка\n');
      },
    );

    test('changed line is refined to a word-level replacement', () {
      final segments = OcrDiff.diff(
        'Договор 123 от 01.01.2026',
        'Договор 123 от 02.02.2026',
      );
      expect(_oldFromSegments(segments), 'Договор 123 от 01.01.2026');
      expect(_newFromSegments(segments), 'Договор 123 от 02.02.2026');
      expect(_joinKind(segments, OcrDiffKind.unchanged), 'Договор 123 от ');
      expect(_joinKind(segments, OcrDiffKind.removed), '01.01.2026');
      expect(_joinKind(segments, OcrDiffKind.added), '02.02.2026');
    });

    test('empty lines are preserved and CRLF is normalised', () {
      final segments = OcrDiff.diff('a\r\n\r\nb', 'a\nb');
      expect(_oldFromSegments(segments), 'a\n\nb');
      expect(_newFromSegments(segments), 'a\nb');
      expect(_joinKind(segments, OcrDiffKind.removed), '\n');

      final crlf = OcrDiff.diff('строка 1\r\nстрока 2', 'строка 1\nстрока 2');
      expect(crlf, [
        const OcrDiffSegment(
          kind: OcrDiffKind.unchanged,
          text: 'строка 1\nстрока 2',
        ),
      ]);
      expect(
        OcrDiff.similarity('строка 1\r\nстрока 2', 'строка 1\nстрока 2'),
        1.0,
      );

      final changed = OcrDiff.diff('a\r\nb', 'a\r\nc');
      expect(_oldFromSegments(changed), 'a\nb');
      expect(_newFromSegments(changed), 'a\nc');
      expect(_joinKind(changed, OcrDiffKind.removed), 'b');
      expect(_joinKind(changed, OcrDiffKind.added), 'c');
    });

    test('empty inputs and similarity boundaries', () {
      final both = OcrDiff.diff('', '');
      expect(both, isEmpty);
      expect(_oldFromSegments(both), '');
      expect(_newFromSegments(both), '');
      expect(OcrDiff.similarity('', ''), 1.0);

      final addedOnly = OcrDiff.diff('', 'текст');
      expect(addedOnly, [
        const OcrDiffSegment(kind: OcrDiffKind.added, text: 'текст'),
      ]);
      expect(OcrDiff.similarity('', 'текст'), 0.0);

      final removedOnly = OcrDiff.diff('текст', '');
      expect(removedOnly, [
        const OcrDiffSegment(kind: OcrDiffKind.removed, text: 'текст'),
      ]);
      expect(OcrDiff.similarity('текст', ''), 0.0);

      expect(OcrDiff.similarity('abcdef', 'abcxyz'), closeTo(0.5, 1e-9));
      expect(OcrDiff.similarity('abc', 'xyz'), 0.0);
      expect(
        OcrDiff.similarity('abcdef', 'abcxyz'),
        OcrDiff.similarity('abcxyz', 'abcdef'),
      );
    });

    test('large texts do not blow up', () {
      final oldLines = List.generate(
        5000,
        (i) => 'строка номер $i: договор поставки',
      );
      final newLines = List.of(oldLines);
      newLines.insert(2500, 'добавленная строка');
      final oldText = oldLines.join('\n');
      final newText = newLines.join('\n');

      final segments = OcrDiff.diff(oldText, newText);
      expect(_oldFromSegments(segments), oldText);
      expect(_newFromSegments(segments), newText);
      expect(_joinKind(segments, OcrDiffKind.added), 'добавленная строка\n');
      expect(OcrDiff.similarity(oldText, newText), greaterThan(0.9));

      final otherOld = List.generate(4200, (i) => 'old line $i').join('\n');
      final otherNew = List.generate(4200, (i) => 'new line $i').join('\n');
      final coarse = OcrDiff.diff(otherOld, otherNew);
      expect(_oldFromSegments(coarse), otherOld);
      expect(_newFromSegments(coarse), otherNew);
      expect(OcrDiff.similarity(otherOld, otherNew), 0.0);
    });
  });

  group('E4 FinancialCalendar', () {
    final base = DateTime(2026, 1, 1);

    test('window boundaries, exclusions and per-currency totals', () {
      final today = DateTime(2026, 1, 1, 15, 30);
      final docs = [
        _doc(id: 'today', due: base, amount: 1000),
        _doc(id: 'd30', due: base.add(const Duration(days: 30)), amount: 500),
        _doc(id: 'd31', due: base.add(const Duration(days: 31)), amount: 300),
        _doc(
          id: 'd90',
          due: base.add(const Duration(days: 90)),
          amount: 200,
          currency: 'USD',
        ),
        _doc(
          id: 'd91',
          due: base.add(const Duration(days: 91)),
          amount: 100,
          currency: 'USD',
        ),
        _doc(
          id: 'd365',
          due: base.add(const Duration(days: 365)),
          amount: 700,
          currency: 'EUR',
        ),
        _doc(id: 'd366', due: base.add(const Duration(days: 366)), amount: 999),
        _doc(
          id: 'yesterday',
          due: base.subtract(const Duration(days: 1)),
          amount: 50,
        ),
        _doc(id: 'zero', due: base.add(const Duration(days: 5)), amount: 0),
        _doc(
          id: 'negative',
          due: base.add(const Duration(days: 5)),
          amount: -10,
        ),
        _doc(
          id: 'deleted',
          due: base.add(const Duration(days: 5)),
          deleted: true,
        ),
        _doc(
          id: 'archived',
          due: base.add(const Duration(days: 5)),
          archived: true,
        ),
        _doc(id: 'done', due: base.add(const Duration(days: 5)), done: true),
      ];

      final result = FinancialCalendar.compute(docs, today: today);
      expect(FinancialCalendar.windows, [30, 90, 365]);
      expect(result.map((window) => window.days).toList(), [30, 90, 365]);
      expect(result.map((window) => window.label).toList(), [
        '30 дн.',
        '90 дн.',
        '12 мес.',
      ]);

      final w30 = result[0];
      expect(w30.items.map((item) => item.documentId).toList(), [
        'today',
        'd30',
      ]);
      expect(w30.items.first.daysLeft, 0);
      expect(w30.items.last.daysLeft, 30);
      expect(w30.totals, hasLength(1));
      expect(w30.totals.single.currency, 'RUB');
      expect(w30.totals.single.amount, 1500);
      expect(w30.totals.single.count, 2);

      final w90 = result[1];
      expect(w90.items.map((item) => item.documentId).toList(), [
        'today',
        'd30',
        'd31',
        'd90',
      ]);
      expect(w90.items.last.daysLeft, 90);
      expect(w90.totals.map((total) => total.currency).toList(), [
        'RUB',
        'USD',
      ]);
      expect(w90.totals[0].amount, 1800);
      expect(w90.totals[0].count, 3);
      expect(w90.totals[1].amount, 200);
      expect(w90.totals[1].count, 1);

      final w365 = result[2];
      expect(w365.items.map((item) => item.documentId).toList(), [
        'today',
        'd30',
        'd31',
        'd90',
        'd91',
        'd365',
      ]);
      expect(w365.items.last.daysLeft, 365);
      expect(w365.totals.map((total) => total.currency).toList(), [
        'RUB',
        'EUR',
        'USD',
      ]);
      expect(
        w365.totals.firstWhere((total) => total.currency == 'RUB').amount,
        1800,
      );
      expect(
        w365.totals.firstWhere((total) => total.currency == 'EUR').amount,
        700,
      );
      expect(
        w365.totals.firstWhere((total) => total.currency == 'USD').amount,
        300,
      );
    });

    test('sorting, currency normalisation and formatTotals', () {
      final today = DateTime(2026, 3, 1);
      final base = DateTime(2026, 3, 10);
      final docs = [
        _doc(id: 'b', title: 'Бета', due: base, amount: 100),
        _doc(id: 'a', title: 'Альфа', due: base, amount: 200),
        _doc(id: 'g', title: 'Гамма', due: base, amount: 300, currency: 'usd'),
        _doc(id: 'd', title: 'Дельта', due: base, amount: 50, currency: ''),
        _doc(id: 'e', title: 'Эхо', due: base, amount: 25, currency: '   '),
        _doc(id: 'earlier', title: 'Я', due: DateTime(2026, 3, 5), amount: 10),
        _doc(id: 'z', title: 'Зет', due: base, amount: 40, currency: 'XYZ'),
      ];

      final windows = FinancialCalendar.compute(docs, today: today);
      final w30 = windows.first;
      expect(w30.items.map((item) => item.title).toList(), [
        'Я',
        'Альфа',
        'Бета',
        'Гамма',
        'Дельта',
        'Зет',
        'Эхо',
      ]);
      expect(
        w30.items.firstWhere((item) => item.documentId == 'g').currency,
        'USD',
      );
      expect(
        w30.items.firstWhere((item) => item.documentId == 'd').currency,
        'RUB',
      );
      expect(
        w30.items.firstWhere((item) => item.documentId == 'e').currency,
        'RUB',
      );
      expect(
        w30.items.firstWhere((item) => item.documentId == 'z').currency,
        'XYZ',
      );
      expect(w30.totals.map((total) => total.currency).toList(), [
        'RUB',
        'USD',
        'XYZ',
      ]);
      expect(w30.totals[0].amount, 385);
      expect(w30.totals[0].count, 5);
      expect(w30.totals[1].amount, 300);
      expect(w30.totals[1].count, 1);
      expect(w30.totals[2].amount, 40);
      expect(w30.totals[2].count, 1);

      expect(formatTotals(const []), '');
      expect(
        formatTotals(const [
          FinancialCurrencyTotal(currency: 'RUB', amount: 385, count: 5),
        ]),
        '385 ₽',
      );
      expect(
        formatTotals(const [
          FinancialCurrencyTotal(currency: 'RUB', amount: 1234, count: 2),
        ]),
        '1 234 ₽',
      );
      expect(
        formatTotals(const [
          FinancialCurrencyTotal(currency: 'USD', amount: 1234.5, count: 1),
        ]),
        r'1 234,50 $',
      );
      expect(formatTotals(w30.totals), r'385 ₽ · 300 $ · 40 XYZ');
      expect(
        FinancialCalendar.formatTotals(w30.totals),
        r'385 ₽ · 300 $ · 40 XYZ',
      );

      expect(currencySymbol('RUB'), '₽');
      expect(currencySymbol('usd'), r'$');
      expect(currencySymbol('EUR'), '€');
      expect(currencySymbol(null), '₽');
      expect(FinancialCalendar.currencySymbol('KZT'), '₸');
    });

    test('empty input returns three empty windows', () {
      final windows = FinancialCalendar.compute(
        const [],
        today: DateTime(2026, 1, 1),
      );
      expect(windows, hasLength(3));
      expect(windows.map((window) => window.days).toList(), [30, 90, 365]);
      for (final window in windows) {
        expect(window.items, isEmpty);
        expect(window.totals, isEmpty);
        expect(formatTotals(window.totals), '');
      }
    });
  });
}
