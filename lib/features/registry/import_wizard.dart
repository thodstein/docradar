import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';

import '../../core/utils/dr_date.dart';

/// Raw tabular data loaded from `.xlsx` or `.csv`.
class ImportTable {
  const ImportTable({
    required this.headers,
    required this.rows,
    this.sheetName = '',
  });
  final List<String> headers;
  final List<List<String>> rows;
  final String sheetName;
}

class ImportPreviewRow {
  ImportPreviewRow({
    required this.rowNumber,
    required this.data,
    this.issueDate,
    this.dueDate,
    this.errors = const [],
  });

  final int rowNumber;
  final Map<String, String> data;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final List<String> errors;

  bool get hasErrors => errors.isNotEmpty;
}

class ImportPreview {
  const ImportPreview({required this.rows, required this.mapping});
  final List<ImportPreviewRow> rows;
  final Map<String, String> mapping;

  int get validCount => rows.where((r) => !r.hasErrors).length;
  int get errorCount => rows.where((r) => r.hasErrors).length;
}

/// Target fields of the Import Wizard in display order.
const importTargetFields = <String, String>{
  'title': 'Название',
  'doc_type': 'Тип',
  'doc_number': '№ документа',
  'owner_name': 'Владелец',
  'category': 'Категория',
  'issue_date': 'Дата выдачи',
  'due_date': 'Срок до',
  'tags': 'Теги',
  'physical_location': 'Место хранения',
  'notes': 'Примечание',
  'issuer': 'Орган / контрагент',
  'estimated_cost': 'Бюджет',
  'currency': 'Валюта',
  'external_number': 'Исходящий №',
  'workspace': 'Пространство',
};

/// Parses uploaded registries, auto-maps columns and validates dates.
class ImportWizardParser {
  const ImportWizardParser._();

  static ImportTable parseBytes(Uint8List bytes, String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.csv') || lower.endsWith('.txt')) {
      return parseCsv(utf8.decode(bytes, allowMalformed: true));
    }
    return parseXlsx(bytes);
  }

  static ImportTable parseXlsx(Uint8List bytes) {
    List<(String, List<List<String>>)> sheets;
    try {
      sheets = _readXlsxSheets(bytes);
    } catch (_) {
      sheets = const [];
    }
    String? bestSheet;
    List<List<String>> bestRows = const [];
    for (final (name, rows) in sheets) {
      final nonEmpty = rows
          .where((r) => r.any((c) => c.trim().isNotEmpty))
          .toList();
      if (nonEmpty.length > bestRows.length) {
        bestRows = nonEmpty;
        bestSheet = name;
      }
    }
    return _fromRawRows(bestRows, sheetName: bestSheet ?? '');
  }

  /// Minimal built-in XLSX reader (OOXML shared strings, inline strings,
  /// numbers and booleans). Uses the same ZIP library as the exporters, so no
  /// third-party spreadsheet dependency is needed.
  static List<(String, List<List<String>>)> _readXlsxSheets(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, String>{};
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final name = f.name.replaceAll('\\', '/');
      if (name == 'xl/sharedStrings.xml' ||
          name == 'xl/workbook.xml' ||
          name == 'xl/_rels/workbook.xml.rels' ||
          name.startsWith('xl/worksheets/') && name.endsWith('.xml')) {
        files[name] = utf8.decode(f.content, allowMalformed: true);
      }
    }
    final shared = <String>[];
    final sharedXml = files['xl/sharedStrings.xml'];
    if (sharedXml != null) {
      for (final m in RegExp(
        r'<si\b[^>]*>([\s\S]*?)</si>',
      ).allMatches(sharedXml)) {
        final sb = StringBuffer();
        for (final t in RegExp(
          r'<t\b[^>]*>([\s\S]*?)</t>',
        ).allMatches(m.group(1) ?? '')) {
          sb.write(_xmlUnescape(t.group(1) ?? ''));
        }
        shared.add(sb.toString());
      }
    }

    // Relationship id -> worksheet path.
    final relTargets = <String, String>{};
    final relsXml = files['xl/_rels/workbook.xml.rels'] ?? '';
    for (final m in RegExp(r'<Relationship\b([^>]*)/?>').allMatches(relsXml)) {
      final attrs = _xmlAttrs(m.group(1) ?? '');
      final id = attrs['Id'];
      var target = attrs['Target'];
      if (id == null || target == null) continue;
      target = target.replaceAll('\\', '/');
      if (target.startsWith('/')) {
        target = target.substring(1);
      } else if (!target.startsWith('xl/')) {
        target = 'xl/$target';
      }
      relTargets[id] = target;
    }

    final order = <String>[];
    final names = <String, String>{};
    final wbXml = files['xl/workbook.xml'] ?? '';
    for (final m in RegExp(r'<sheet\b([^>]*)/?>').allMatches(wbXml)) {
      final attrs = _xmlAttrs(m.group(1) ?? '');
      final rid = attrs['r:id'] ?? attrs['id'];
      final target = rid == null ? null : relTargets[rid];
      if (target == null || !files.containsKey(target)) continue;
      order.add(target);
      names[target] = attrs['name'] ?? 'Лист ${order.length}';
    }
    if (order.isEmpty) {
      // Fallback: worksheet files in archive order.
      final ws =
          files.keys
              .where(
                (k) => k.startsWith('xl/worksheets/') && k.endsWith('.xml'),
              )
              .toList()
            ..sort();
      for (var i = 0; i < ws.length; i++) {
        order.add(ws[i]);
        names[ws[i]] = 'Лист ${i + 1}';
      }
    }

    final result = <(String, List<List<String>>)>[];
    for (final path in order) {
      final xml = files[path] ?? '';
      final rows = <List<String>>[];
      for (final rm in RegExp(
        r'<row\b[^>]*>([\s\S]*?)</row>',
      ).allMatches(xml)) {
        final cells = <String>[];
        var nextCol = 0;
        for (final cm in RegExp(
          r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)',
        ).allMatches(rm.group(1) ?? '')) {
          final attrs = _xmlAttrs(cm.group(1) ?? '');
          final ref = attrs['r'] ?? '';
          final col = _xlsxColIndex(ref);
          final index = col ?? nextCol;
          while (cells.length < index) {
            cells.add('');
          }
          final type = attrs['t'] ?? '';
          final inner = cm.group(2) ?? '';
          String value;
          if (type == 's') {
            final v =
                RegExp(r'<v\b[^>]*>([\s\S]*?)</v>')
                    .firstMatch(inner)
                    ?.group(1) ??
                '';
            final si = int.tryParse(v.trim());
            value = si != null && si >= 0 && si < shared.length
                ? shared[si]
                : '';
          } else if (type == 'inlineStr') {
            final sb = StringBuffer();
            for (final t in RegExp(
              r'<t\b[^>]*>([\s\S]*?)</t>',
            ).allMatches(inner)) {
              sb.write(_xmlUnescape(t.group(1) ?? ''));
            }
            value = sb.toString();
          } else if (type == 'b') {
            final v =
                RegExp(r'<v\b[^>]*>([\s\S]*?)</v>')
                    .firstMatch(inner)
                    ?.group(1) ??
                '';
            value = v.trim() == '1' ? 'да' : 'нет';
          } else {
            final v = RegExp(r'<v\b[^>]*>([\s\S]*?)</v>')
                .firstMatch(inner)
                ?.group(1);
            if (v != null) {
              value = v.trim();
              final d = double.tryParse(value);
              if (d != null && d == d.roundToDouble()) {
                value = d.toInt().toString();
              }
            } else {
              final sb = StringBuffer();
              for (final t in RegExp(
                r'<t\b[^>]*>([\s\S]*?)</t>',
              ).allMatches(inner)) {
                sb.write(_xmlUnescape(t.group(1) ?? ''));
              }
              value = sb.toString();
            }
          }
          final clean = value.trim();
          if (index < cells.length) {
            cells[index] = clean;
          } else {
            cells.add(clean);
          }
          nextCol = index + 1;
        }
        rows.add(cells);
      }
      result.add((names[path] ?? path, rows));
    }
    return result;
  }

  static Map<String, String> _xmlAttrs(String raw) {
    final out = <String, String>{};
    for (final m in RegExp(
      r'''([A-Za-z_][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
    ).allMatches(raw)) {
      out[m.group(1)!] = _xmlUnescape(m.group(2) ?? m.group(3) ?? '');
    }
    return out;
  }

  static String _xmlUnescape(String input) {
    if (!input.contains('&')) return input;
    return input.replaceAllMapped(
      RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'),
      (m) {
        final e = m.group(1)!;
        switch (e) {
          case 'amp':
            return '&';
          case 'lt':
            return '<';
          case 'gt':
            return '>';
          case 'quot':
            return '"';
          case 'apos':
            return "'";
        }
        if (e.startsWith('#x') || e.startsWith('#X')) {
          final code = int.tryParse(e.substring(2), radix: 16);
          return code == null ? m.group(0)! : String.fromCharCode(code);
        }
        if (e.startsWith('#')) {
          final code = int.tryParse(e.substring(1));
          return code == null ? m.group(0)! : String.fromCharCode(code);
        }
        return m.group(0)!;
      },
    );
  }

  /// Converts an A1-style cell reference ("B7") into a zero-based column index.
  static int? _xlsxColIndex(String ref) {
    var col = 0;
    var seen = false;
    for (final unit in ref.toUpperCase().codeUnits) {
      if (unit >= 65 && unit <= 90) {
        col = col * 26 + (unit - 64);
        seen = true;
      } else {
        break;
      }
    }
    return seen ? col - 1 : null;
  }

  static ImportTable parseCsv(String content) {
    final text = content.startsWith('\uFEFF') ? content.substring(1) : content;
    final firstLine = text
        .split(RegExp(r'\r?\n'))
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    final delimiter = firstLine.contains(';')
        ? ';'
        : (firstLine.contains('\t') ? '\t' : ',');
    final parsed = CsvDecoder(
      fieldDelimiter: delimiter,
      dynamicTyping: false,
    ).convert(text);
    final rows = parsed
        .map((row) => row.map((c) => c?.toString().trim() ?? '').toList())
        .where((r) => r.any((c) => c.isNotEmpty))
        .toList();
    return _fromRawRows(rows);
  }

  static ImportTable _fromRawRows(
    List<List<String>> raw, {
    String sheetName = '',
  }) {
    if (raw.isEmpty)
      return ImportTable(
        headers: const [],
        rows: const [],
        sheetName: sheetName,
      );
    final width = raw
        .map((r) => r.length)
        .fold<int>(0, (m, l) => l > m ? l : m);
    final headers = List.generate(width, (i) {
      final h = i < raw.first.length ? raw.first[i].trim() : '';
      return h.isEmpty ? 'Колонка ${i + 1}' : h;
    });
    final rows = <List<String>>[];
    for (final r in raw.skip(1)) {
      final padded = List.generate(
        width,
        (i) => i < r.length ? r[i].trim() : '',
      );
      if (padded.any((c) => c.isNotEmpty)) rows.add(padded);
    }
    return ImportTable(headers: headers, rows: rows, sheetName: sheetName);
  }

  /// Suggests `targetField -> sourceHeader` mapping from header names.
  static Map<String, String> autoMap(List<String> headers) {
    final result = <String, String>{};
    for (final header in headers) {
      final h = header.toLowerCase().replaceAll('ё', 'е').trim();
      String? field;
      if (h.contains('назван') ||
          h == 'title' ||
          h.contains('документ') &&
              !h.contains('тип') &&
              !h.contains('номер') &&
              !h.contains('№')) {
        field = 'title';
      } else if (h.contains('тип') || h == 'type' || h.contains('вид')) {
        field = 'doc_type';
      } else if (h.contains('исходящ') ||
          h.contains('исх.') ||
          h.contains('external_number') ||
          h.contains('внешний номер')) {
        field = 'external_number';
      } else if (h.contains('номер') ||
          h.contains('№') ||
          h.contains('doc_number')) {
        field = 'doc_number';
      } else if (h.contains('пространств') ||
          h.contains('папк') ||
          h.contains('workspace')) {
        field = 'workspace';
      } else if (h.contains('валют') || h.contains('currency')) {
        field = 'currency';
      } else if (h.contains('владел') ||
          h.contains('сотрудник') ||
          h.contains('фио') ||
          h.contains('owner')) {
        field = 'owner_name';
      } else if (h.contains('категор')) {
        field = 'category';
      } else if (h.contains('выдач') ||
          h.contains('получен') ||
          h.contains('дата документа')) {
        field = 'issue_date';
      } else if (h.contains('срок') ||
          h.contains('действ') ||
          h.contains('дедлайн') ||
          h.contains('due')) {
        field = 'due_date';
      } else if (h.contains('тег') || h.contains('tag')) {
        field = 'tags';
      } else if (h.contains('хранен') ||
          h.contains('оригинал') ||
          h.contains('место') ||
          h.contains('location')) {
        field = 'physical_location';
      } else if (h.contains('примеч') ||
          h.contains('замет') ||
          h.contains('note') ||
          h.contains('коммент')) {
        field = 'notes';
      } else if (h.contains('орган') ||
          h.contains('контрагент') ||
          h.contains('кем выдан') ||
          h.contains('выдан') ||
          h.contains('issuer')) {
        field = 'issuer';
      } else if (h.contains('бюджет') ||
          h.contains('стоим') ||
          h.contains('стоимость') ||
          h.contains('cost') ||
          h.contains('пошлин')) {
        field = 'estimated_cost';
      } else if (h.contains('дата') || h == 'date') {
        field = 'issue_date';
      }
      if (field != null && !result.containsKey(field)) {
        result[field] = header;
      }
    }
    return result;
  }

  static String normalizeDocType(String raw) {
    final v = raw.toLowerCase().replaceAll('ё', 'е').trim();
    if (v.contains('предписан') ||
        v.contains('приказ') ||
        v.contains('prescription'))
      return 'prescription';
    if (v.contains('договор') ||
        v.contains('контракт') ||
        v.contains('contract'))
      return 'contract';
    if (v.contains('письм') ||
        v.contains('запрос') ||
        v.contains('входящ') ||
        v.contains('корреспонден') ||
        v.contains('correspondence')) {
      return 'correspondence';
    }
    if (v.contains('период') ||
        v.contains('регламент') ||
        v.contains('поверк') ||
        v.contains('recurring'))
      return 'recurring';
    return 'standard';
  }

  /// Parses a date cell from CSV/text (`дд.мм.гггг`, ISO, Russian textual) or
  /// from an XLSX numeric cell holding an Excel serial date (days since
  /// 1899-12-30, e.g. 45418 → 06.05.2024).
  static DateTime? parseCellDate(String raw) {
    final direct = parseRuDate(raw);
    if (direct != null) return direct;
    final t = raw.trim();
    if (RegExp(r'^\d{5}(\.\d+)?$').hasMatch(t)) {
      final serial = int.parse(t.split('.').first);
      if (serial >= 20000 && serial <= 80000) {
        final base = DateTime.utc(1899, 12, 30).add(Duration(days: serial));
        return DateTime(base.year, base.month, base.day);
      }
    }
    return null;
  }

  static ImportPreview buildPreview(
    ImportTable table,
    Map<String, String> mapping,
  ) {
    final headerIndex = {
      for (var i = 0; i < table.headers.length; i++) table.headers[i]: i,
    };
    final rows = <ImportPreviewRow>[];
    for (var i = 0; i < table.rows.length; i++) {
      final raw = table.rows[i];
      final data = <String, String>{};
      for (final field in importTargetFields.keys) {
        final source = mapping[field];
        final idx = source == null ? null : headerIndex[source];
        data[field] = idx == null || idx >= raw.length ? '' : raw[idx].trim();
      }
      final errors = <String>[];
      if ((data['title'] ?? '').isEmpty)
        errors.add('Не указано название документа');
      final issueRaw = data['issue_date'] ?? '';
      final dueRaw = data['due_date'] ?? '';
      final issue = parseCellDate(issueRaw);
      final due = parseCellDate(dueRaw);
      if (issueRaw.isNotEmpty && issue == null)
        errors.add('Не удалось разобрать дату выдачи: «$issueRaw»');
      if (dueRaw.isNotEmpty && due == null)
        errors.add('Не удалось разобрать срок до: «$dueRaw»');
      if (issue != null && due != null && due.isBefore(issue))
        errors.add('Срок до раньше даты выдачи');
      data['doc_type'] = normalizeDocType(data['doc_type'] ?? '');
      rows.add(
        ImportPreviewRow(
          rowNumber: i + 2,
          data: data,
          issueDate: issue,
          dueDate: due,
          errors: errors,
        ),
      );
    }
    return ImportPreview(rows: rows, mapping: Map.unmodifiable(mapping));
  }
}
