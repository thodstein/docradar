import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../services/font_service.dart';

/// Input data for [CoverLetterGenerator.render].
class CoverLetterContext {
  const CoverLetterContext({
    this.docTitle = '',
    this.docType = '',
    this.docNumber,
    this.issueDate,
    this.issuer,
    this.ownerName,
    this.dueDate,
    this.executedItems = const <String>[],
    this.attachments = const <String>[],
    this.today,
    this.addressee,
  });

  final String docTitle;
  final String docType;
  final String? docNumber;
  final DateTime? issueDate;
  final String? issuer;
  final String? ownerName;
  final DateTime? dueDate;
  final List<String> executedItems;
  final List<String> attachments;
  final DateTime? today;
  final String? addressee;
}

/// Builds a cover letter / motion text from an editable template and
/// exports it as a Cyrillic-capable A4 PDF.
class CoverLetterGenerator {
  CoverLetterGenerator._();

  static const String defaultTemplate = '''
Кому: {addressee}
От: {owner}

СОПРОВОДИТЕЛЬНОЕ ПИСЬМО / ХОДАТАЙСТВО

Настоящим направляю документы по документу «{title}» № {number} от {date} (выд.: {issuer}).

Срок исполнения: {due_date}.
Исполненные пункты:
{executed_items}

Приложения:
{attachments}

Дата: {today}

Подпись: {owner}
''';

  static const Map<String, String> _typeLabels = <String, String>{
    'prescription': 'Предписание',
    'contract': 'Договор',
    'correspondence': 'Входящее письмо',
    'recurring': 'Периодический регламент',
    'standard': 'Документ',
  };

  static String render(String template, CoverLetterContext ctx) {
    final values = <String, String>{
      'number': _valueOrDash(ctx.docNumber),
      'date': ctx.issueDate == null ? '—' : _formatDate(ctx.issueDate!),
      'issuer': _valueOrDash(ctx.issuer),
      'title': _title(ctx),
      'owner': _valueOrDash(ctx.ownerName),
      'due_date': ctx.dueDate == null ? '—' : _formatDate(ctx.dueDate!),
      'today': _formatDate(ctx.today ?? DateTime.now()),
      'executed_items': _numberedList(ctx.executedItems),
      'attachments': _numberedList(ctx.attachments),
      'addressee': _valueOrDash(ctx.addressee),
    };
    var result = template;
    for (final entry in values.entries) {
      result = result.replaceAll('{${entry.key}}', entry.value);
    }
    // Never leave raw placeholders in the generated letter.
    result = result.replaceAll(RegExp(r'\{[^{}]*\}'), '');
    return result;
  }

  static String buildTxt(
    CoverLetterContext ctx, {
    String template = defaultTemplate,
  }) => render(template, ctx);

  static Future<Uint8List> buildPdf(String text) async {
    final fonts = await FontService.load();
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final pdf = pw.Document(
      title: 'Сопроводительное письмо',
      author: 'DocRadar',
      creator: 'DocRadar',
      subject: 'Сопроводительное письмо / ходатайство',
      compress: true,
    );
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(48, 44, 48, 44),
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        build: (context) => <pw.Widget>[
          for (final line in lines)
            if (line.trim().isEmpty)
              pw.SizedBox(height: 8)
            else
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Text(
                  line,
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 11,
                    lineSpacing: 2,
                    color: PdfColors.blueGrey900,
                  ),
                ),
              ),
        ],
      ),
    );
    return Uint8List.fromList(await pdf.save());
  }

  static String _title(CoverLetterContext ctx) {
    final title = ctx.docTitle.trim();
    if (title.isNotEmpty) return title;
    final type = ctx.docType.trim();
    if (type.isEmpty) return '—';
    final mapped = _typeLabels[type.toLowerCase()];
    return mapped ?? type;
  }

  static String _valueOrDash(String? value) {
    final trimmed = (value ?? '').trim();
    return trimmed.isEmpty ? '—' : trimmed;
  }

  static String _numberedList(List<String> items) {
    final cleaned = items
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
    if (cleaned.isEmpty) return '—';
    final buffer = StringBuffer();
    for (var i = 0; i < cleaned.length; i++) {
      if (i > 0) buffer.write('\n');
      buffer.write('${i + 1}. ${cleaned[i]}');
    }
    return buffer.toString();
  }

  static String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year.toString().padLeft(4, '0')}';
  }
}
