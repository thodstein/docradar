import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../core/calendar/traffic_light_evaluator.dart';

/// Flattened row consumed by XLSX / PDF reports. It is built from
/// `DocumentView` so reports always reflect the same traffic-light logic.
class ReportDocumentRow {
  const ReportDocumentRow({
    required this.title,
    required this.docType,
    required this.status,
    this.docNumber = '',
    this.issueDate,
    this.dueDate,
    this.ownerName = '',
    this.issuer = '',
    this.category = '',
    this.physicalLocation = '',
    this.estimatedCost,
    this.currency = 'RUB',
    this.tags = '',
    this.notes = '',
    this.workspaceName = '',
    this.daysLeft,
    this.submitByDate,
    this.custodyHolder = '',
    this.custodyReturnDue,
  });

  final String title;
  final String docType;
  final TrafficStatus status;
  final String docNumber;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final String ownerName;
  final String issuer;
  final String category;
  final String physicalLocation;
  final double? estimatedCost;
  final String currency;
  final String tags;
  final String notes;
  final String workspaceName;
  final int? daysLeft;
  final DateTime? submitByDate;
  final String custodyHolder;
  final DateTime? custodyReturnDue;

  String get docTypeRu => switch (docType) {
    'standard' => 'Документ со сроком',
    'correspondence' => 'Входящее письмо',
    'prescription' => 'Предписание',
    'contract' => 'Договор / контракт',
    'recurring' => 'Периодический регламент',
    _ => docType,
  };
}

/// One cell of the Control Matrix (Pivot): owner × document type.
class ReportMatrixCell {
  const ReportMatrixCell({
    required this.status,
    this.dueDate,
    this.title = '',
    this.daysLeft,
  });

  final TrafficStatus status;
  final DateTime? dueDate;
  final String title;
  final int? daysLeft;
}

/// Generates a real OOXML `.xlsx` workbook: styled traffic-light cells, frozen
/// header, auto-filter, auto-width columns and a separate «Сводка» sheet with
/// statuses, categories and renewal budget.
class XlsxExporter {
  const XlsxExporter._();

  static const columns = <(String, double)>[
    ('Статус', 16),
    ('Осталось дней', 12),
    ('Тип', 20),
    ('Название', 38),
    ('№ документа', 16),
    ('Дата выдачи', 13),
    ('Срок до', 13),
    ('Владелец', 22),
    ('Орган / контрагент', 26),
    ('Категория', 20),
    ('Место оригинала', 24),
    ('Бюджет', 13),
    ('Валюта', 8),
    ('Теги', 22),
    ('Окно подачи', 13),
    ('Примечание', 32),
  ];

  static Uint8List buildDocumentsWorkbook(
    List<ReportDocumentRow> rows, {
    String title = 'Реестр документов',
    DateTime? generatedAt,
  }) {
    final now = generatedAt ?? DateTime.now();
    final sheet = _sheet(
      rows: [_headerRow(), for (final r in rows) _documentRow(r)],
      columnWidths: columns.map((c) => c.$2).toList(),
      freezeHeader: true,
      autoFilter: true,
    );

    final summaryRows = <List<_XCell>>[
      [_text(title), _text(''), _text(''), _text('')],
      [_text('Сформировано'), _date(now), _text(''), _text('')],
      [_text(''), _text(''), _text(''), _text('')],
      [
        _header('Статус'),
        _header('Количество'),
        _text(''),
        _header('Категория'),
      ],
    ];
    // Category stats prepare separately; fill status rows first.
    final statusCounts = <TrafficStatus, int>{};
    for (final r in rows) {
      statusCounts[r.status] = (statusCounts[r.status] ?? 0) + 1;
    }
    final categories = <String, ({int count, Map<String, double> budgets})>{};
    final totalBudgets = <String, double>{};
    String currencyCode(ReportDocumentRow r) =>
        r.currency.trim().isEmpty ? 'RUB' : r.currency.trim().toUpperCase();
    for (final r in rows) {
      final key = r.category.trim().isEmpty
          ? 'Без категории'
          : r.category.trim();
      final prev = categories[key] ?? (count: 0, budgets: <String, double>{});
      final budgets = Map<String, double>.of(prev.budgets);
      final cost = r.estimatedCost ?? 0;
      if (cost != 0) {
        final code = currencyCode(r);
        budgets[code] = (budgets[code] ?? 0) + cost;
        totalBudgets[code] = (totalBudgets[code] ?? 0) + cost;
      }
      categories[key] = (count: prev.count + 1, budgets: budgets);
    }
    final statusList =
        TrafficStatus.values.where((s) => statusCounts[s] != null).toList()
          ..sort(
            (a, b) => (statusCounts[b] ?? 0).compareTo(statusCounts[a] ?? 0),
          );
    final categoryList = categories.entries.toList()
      ..sort((a, b) => b.value.count.compareTo(a.value.count));

    final maxLen = statusList.length > categoryList.length
        ? statusList.length
        : categoryList.length;
    for (var i = 0; i < maxLen; i++) {
      final row = <_XCell>[];
      if (i < statusList.length) {
        final s = statusList[i];
        row.add(_styled(s.labelRu, statusStyle(s)));
        row.add(_number(statusCounts[s] ?? 0, style: _S.textCenter));
      } else {
        row.addAll([_text(''), _text('')]);
      }
      row.add(_text(''));
      if (i < categoryList.length) {
        final e = categoryList[i];
        row.add(_text(e.key));
        row.add(_number(e.value.count, style: _S.textCenter));
        row.add(_text(_groupedMoney(e.value.budgets)));
      } else {
        row.addAll([_text(''), _text(''), _text('')]);
      }
      summaryRows.add(row);
    }
    summaryRows.add([_text(''), _text(''), _text(''), _text('')]);
    summaryRows.add([
      _styled('Итого документов', _S.section),
      _number(rows.length, style: _S.sectionCenter),
      _text(''),
      _text(''),
    ]);
    summaryRows.add([
      _styled('Плановый бюджет продлений (по валютам)', _S.section),
      _text(_groupedMoney(totalBudgets)),
      _text(''),
      _text(''),
    ]);

    final summarySheet = _sheet(
      rows: summaryRows,
      columnWidths: const [32, 16, 3, 30, 14, 16, 12],
      freezeHeader: false,
      autoFilter: false,
    );

    return _workbook([('Реестр', sheet), ('Сводка', summarySheet)]);
  }

  /// Generates an OOXML workbook for the Control Matrix (Pivot): rows are
  /// owners, columns are document types, cells carry the due date with the
  /// traffic-light fill; absent combinations are marked «отсутствует».
  static Uint8List buildMatrixWorkbook({
    required List<String> rowLabels,
    required List<String> columnLabels,
    required List<List<ReportMatrixCell?>> cells,
    String title = 'Матрица контроля',
    DateTime? generatedAt,
  }) {
    final now = generatedAt ?? DateTime.now();
    final headerRow = <_XCell>[
      _header('Владелец / Вид документа'),
      for (final c in columnLabels) _header(c),
    ];
    final rows = <List<_XCell>>[headerRow];
    final statusCounts = <TrafficStatus, int>{};
    var absent = 0;
    for (var r = 0; r < rowLabels.length; r++) {
      final row = <_XCell>[_styled(rowLabels[r], _S.text)];
      for (var c = 0; c < columnLabels.length; c++) {
        final cell = r < cells.length && c < cells[r].length
            ? cells[r][c]
            : null;
        if (cell == null) {
          absent++;
          row.add(_styled('отсутствует', _S.statusNeutral));
        } else {
          statusCounts[cell.status] = (statusCounts[cell.status] ?? 0) + 1;
          final style = statusStyle(cell.status);
          row.add(
            _styled(
              cell.dueDate == null ? 'бессрочно' : _fmtDate(cell.dueDate!),
              style,
            ),
          );
        }
      }
      rows.add(row);
    }
    final sheet = _sheet(
      rows: rows,
      columnWidths: [28, for (final _ in columnLabels) 18],
      freezeHeader: true,
      autoFilter: true,
    );

    final summaryRows = <List<_XCell>>[
      [_text(title), _text(''), _text('')],
      [_text('Сформировано'), _date(now), _text('')],
      [_text(''), _text(''), _text('')],
      [_header('Статус'), _header('Ячеек'), _header('Доля')],
    ];
    final total = rowLabels.length * columnLabels.length;
    for (final s in TrafficStatus.values) {
      final count = statusCounts[s] ?? 0;
      if (count == 0) continue;
      final share = total == 0 ? 0.0 : count / total;
      summaryRows.add([
        _styled(s.labelRu, statusStyle(s)),
        _number(count, style: _S.textCenter),
        _styled('${(share * 100).toStringAsFixed(1)}%', _S.textCenter),
      ]);
    }
    if (absent > 0) {
      final share = total == 0 ? 0.0 : absent / total;
      summaryRows.add([
        _styled('отсутствует', _S.statusNeutral),
        _number(absent, style: _S.textCenter),
        _styled('${(share * 100).toStringAsFixed(1)}%', _S.textCenter),
      ]);
    }
    summaryRows.add([_text(''), _text(''), _text('')]);
    summaryRows.add([
      _styled('Всего ячеек', _S.section),
      _number(total, style: _S.sectionCenter),
      _text(''),
    ]);

    final summarySheet = _sheet(
      rows: summaryRows,
      columnWidths: const [32, 14, 14],
      freezeHeader: false,
      autoFilter: false,
    );
    return _workbook([('Матрица', sheet), ('Сводка', summarySheet)]);
  }

  /// Generic tabular workbook (used for the audit journal and other exports):
  /// first row is a bold header with auto-filter, followed by plain rows and
  /// a «Сводка» sheet with generation date and row count.
  static Uint8List buildTableWorkbook({
    required String sheetName,
    required List<String> headers,
    required List<List<String>> rows,
    List<double>? columnWidths,
    String title = 'Отчёт',
    DateTime? generatedAt,
  }) {
    final widths =
        columnWidths ??
        [
          for (final h in headers)
            (h.length * 1.5 + 6).clamp(12.0, 48.0).toDouble(),
        ];
    final data = <List<_XCell>>[
      [for (final h in headers) _header(h)],
      for (final r in rows)
        [
          for (var i = 0; i < headers.length; i++)
            _text(i < r.length ? r[i] : ''),
        ],
    ];
    final sheet = _sheet(
      rows: data,
      columnWidths: widths,
      freezeHeader: true,
      autoFilter: true,
    );
    final meta = _sheet(
      rows: [
        [_text(title), _text('')],
        [_text('Сформировано'), _date(generatedAt ?? DateTime.now())],
        [_text('Строк'), _number(rows.length, style: _S.textCenter)],
      ],
      columnWidths: const [32, 20],
      freezeHeader: false,
      autoFilter: false,
    );
    return _workbook([(sheetName, sheet), ('Сводка', meta)]);
  }

  static String _fmtDate(DateTime d) =>
      '${_d2(d.day)}.${_d2(d.month)}.${d.year}';
  static String _d2(int n) => n < 10 ? '0$n' : '$n';

  static int statusStyle(TrafficStatus s) => switch (s) {
    TrafficStatus.overdue => _S.statusOverdue,
    TrafficStatus.critical => _S.statusCritical,
    TrafficStatus.warning => _S.statusWarning,
    TrafficStatus.inProgress => _S.statusInProgress,
    TrafficStatus.ok => _S.statusOk,
    TrafficStatus.archived || TrafficStatus.done => _S.statusNeutral,
  };

  static _XCell _header(String v) => _styled(v, _S.header);

  static List<_XCell> _headerRow() => [for (final c in columns) _header(c.$1)];

  static List<_XCell> _documentRow(ReportDocumentRow r) => [
    _styled(r.status.labelRu, statusStyle(r.status)),
    _number(r.daysLeft ?? '', style: _S.textCenter),
    _text(r.docTypeRu),
    _text(r.title),
    _text(r.docNumber),
    r.issueDate == null ? _text('') : _date(r.issueDate!),
    r.dueDate == null ? _text('') : _date(r.dueDate!),
    _text(r.ownerName),
    _text(r.issuer),
    _text(r.category),
    _text(r.physicalLocation),
    r.estimatedCost == null ? _text('') : _money(r.estimatedCost!),
    _text(r.currency),
    _text(r.tags),
    r.submitByDate == null ? _text('') : _date(r.submitByDate!),
    _text(r.notes),
  ];

  static Uint8List _workbook(List<(String, String)> sheets) {
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    final overrides = StringBuffer()
      ..write(
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
      )
      ..write(
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
      );
    for (var i = 0; i < sheets.length; i++) {
      overrides.write(
        '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    add(
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>$overrides</Types>',
    );
    add(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
    );

    final sheetTags = StringBuffer();
    final relTags = StringBuffer();
    for (var i = 0; i < sheets.length; i++) {
      final n = i + 1;
      final safeName = _xml(sheets[i].$1);
      sheetTags.write('<sheet name="$safeName" sheetId="$n" r:id="rId$n"/>');
      relTags.write(
        '<Relationship Id="rId$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$n.xml"/>',
      );
      add('xl/worksheets/sheet$n.xml', sheets[i].$2);
    }
    final stylesRelId = sheets.length + 1;
    relTags.write(
      '<Relationship Id="rId$stylesRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>',
    );
    add(
      'xl/workbook.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<sheets>$sheetTags</sheets></workbook>',
    );
    add(
      'xl/_rels/workbook.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$relTags</Relationships>',
    );
    add('xl/styles.xml', _stylesXml);
    final encoded = ZipEncoder().encodeBytes(archive);
    return encoded;
  }

  static String _sheet({
    required List<List<_XCell>> rows,
    required List<double> columnWidths,
    required bool freezeHeader,
    required bool autoFilter,
  }) {
    final b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
      );
    if (freezeHeader) {
      b.write(
        '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
      );
    }
    if (autoFilter) {
      final lastCol = _colName(columnWidths.length);
      final lastRow = rows.isEmpty ? 1 : rows.length;
      b.write('<autoFilter ref="A1:$lastCol$lastRow"/>');
    }
    b.write('<cols>');
    for (var i = 0; i < columnWidths.length; i++) {
      b.write(
        '<col min="${i + 1}" max="${i + 1}" width="${columnWidths[i]}" customWidth="1"/>',
      );
    }
    b.write('</cols><sheetData>');
    for (var r = 0; r < rows.length; r++) {
      b.write(
        '<row r="${r + 1}"${r == 0 && freezeHeader ? ' ht="24" customHeight="1"' : ''}>',
      );
      final row = rows[r];
      for (var c = 0; c < row.length; c++) {
        b.write(row[c].xml('${_colName(c + 1)}${r + 1}'));
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }

  static String _colName(int index) {
    var n = index;
    final out = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      out.write(String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    return out.toString().split('').reversed.join();
  }

  static String _xml(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _esc(String input) {
    // Strip characters that are illegal in XML 1.0 (control chars except tab/LF/CR).
    return _xml(input.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''));
  }

  static _XCell _text(String v) => _XCell.string(v, _S.text);
  static _XCell _styled(String v, int style) => _XCell.string(v, style);
  static _XCell _number(Object v, {required int style}) => _XCell.raw(v, style);
  static _XCell _date(DateTime d) => _XCell.raw(
    DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(1899, 12, 30)).inDays,
    _S.date,
  );
  static _XCell _money(double v) => _XCell.raw(v, _S.money);

  /// Human-readable per-currency total for summary cards (never mixes currencies).
  static String formatCurrencyTotals(Map<String, double> totals) =>
      _groupedMoney(totals);

  /// Per-currency total string for the summary sheet (never mixes currencies).
  static String _groupedMoney(Map<String, double> totals) {
    const symbols = {
      'USD': r'$',
      'EUR': '€',
      'KZT': '₸',
      'CNY': '¥',
      'BYN': 'Br',
    };
    final parts = <String>[];
    final entries = totals.entries.where((e) => e.value != 0).toList()
      ..sort((a, b) {
        if (a.key == b.key) return 0;
        if (a.key == 'RUB') return -1;
        if (b.key == 'RUB') return 1;
        return a.key.compareTo(b.key);
      });
    for (final entry in entries) {
      final s = entry.value.round().toString();
      final b = StringBuffer();
      for (var i = 0; i < s.length; i++) {
        if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
        b.write(s[i]);
      }
      parts.add('$b ${symbols[entry.key] ?? '₽'}');
    }
    return parts.isEmpty ? '—' : parts.join(' + ');
  }

  static const _stylesXml =
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="2"><numFmt numFmtId="164" formatCode="dd.mm.yyyy"/><numFmt numFmtId="165" formatCode="#,##0.00"/></numFmts>
<fonts count="4">
<font><sz val="11"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><color rgb="FF0F172A"/><name val="Calibri"/></font>
<font><b/><sz val="14"/><color rgb="FF0F172A"/><name val="Calibri"/></font>
</fonts>
<fills count="10">
<fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF1E293B"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFDC2626"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFEA580C"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFFDE68A"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF2563EB"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFBBF7D0"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFCBD5E1"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFE2E8F0"/><bgColor indexed="64"/></patternFill></fill>
</fills>
<borders count="2">
<border><left/><right/><top/><bottom/><diagonal/></border>
<border><left style="thin"><color rgb="FFCBD5E1"/></left><right style="thin"><color rgb="FFCBD5E1"/></right><top style="thin"><color rgb="FFCBD5E1"/></top><bottom style="thin"><color rgb="FFCBD5E1"/></bottom><diagonal/></border>
</borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="14">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>
<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="center" vertical="top"/></xf>
<xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="right" vertical="top"/></xf>
<xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="1" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="2" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="1" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="2" fillId="7" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="0" fillId="8" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="2" fillId="9" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''';
}

abstract class _S {
  static const header = 1;
  static const text = 2;
  static const date = 3;
  static const money = 4;
  static const statusOverdue = 5;
  static const statusCritical = 6;
  static const statusWarning = 7;
  static const statusInProgress = 8;
  static const statusOk = 9;
  static const statusNeutral = 10;
  static const section = 12;
  static const textCenter = 13;
  static const sectionCenter = 13;
}

class _XCell {
  const _XCell.string(this.value, this.style) : numeric = false;
  const _XCell.raw(this.value, this.style) : numeric = true;

  final Object value;
  final int style;
  final bool numeric;

  String xml(String ref) {
    if (!numeric) {
      final text = XlsxExporter._esc(value.toString());
      return '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">$text</t></is></c>';
    }
    return '<c r="$ref" s="$style"><v>$value</v></c>';
  }
}
