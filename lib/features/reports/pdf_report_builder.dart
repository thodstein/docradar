import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/pdf/pdf_bundle_builder.dart';
import '../../core/utils/dr_date.dart';
import 'xlsx_exporter.dart';

/// Printable A4 report «Отчёт по контролю сроков / предписаний / комплектности».
class PdfReportBuilder {
  const PdfReportBuilder._();

  static Future<Uint8List> buildDocumentReport(
    List<ReportDocumentRow> rows, {
    required BundleFonts fonts,
    String title = 'Отчёт по контролю сроков',
    String subtitle = '',
    DateTime? generatedAt,
  }) async {
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final now = generatedAt ?? DateTime.now();
    final pdf = pw.Document(
      title: title,
      author: 'DocRadar',
      creator: 'DocRadar',
      compress: true,
    );
    final counts = <TrafficStatus, int>{};
    for (final r in rows) {
      counts[r.status] = (counts[r.status] ?? 0) + 1;
    }
    final totalBudgets = <String, double>{};
    for (final r in rows) {
      final cost = r.estimatedCost ?? 0;
      if (cost == 0) continue;
      final code = r.currency.trim().isEmpty
          ? 'RUB'
          : r.currency.trim().toUpperCase();
      totalBudgets[code] = (totalBudgets[code] ?? 0) + cost;
    }
    final sorted = [...rows]
      ..sort((a, b) {
        final at = a.status.index - b.status.index;
        if (at != 0) return at;
        final ad = a.daysLeft ?? 999999;
        final bd = b.daysLeft ?? 999999;
        return ad.compareTo(bd);
      });

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 30),
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        header: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'DOCRADAR',
              style: pw.TextStyle(
                font: bold,
                fontSize: 9,
                letterSpacing: 2,
                color: PdfColors.teal700,
              ),
            ),
            pw.Text(
              formatDateLongRu(now),
              style: pw.TextStyle(
                font: regular,
                fontSize: 8,
                color: PdfColors.blueGrey500,
              ),
            ),
          ],
        ),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Сформировано локально. Данные не передавались во внешние сервисы.',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7,
                color: PdfColors.blueGrey500,
              ),
            ),
            pw.Text(
              'Стр. ${context.pageNumber} из ${context.pagesCount}',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7,
                color: PdfColors.blueGrey500,
              ),
            ),
          ],
        ),
        build: (context) => [
          pw.Text(
            title,
            style: pw.TextStyle(
              font: bold,
              fontSize: 20,
              color: PdfColors.blueGrey900,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            pw.SizedBox(height: 3),
            pw.Text(
              subtitle,
              style: pw.TextStyle(
                font: regular,
                fontSize: 9.5,
                color: PdfColors.blueGrey600,
              ),
            ),
          ],
          pw.SizedBox(height: 12),
          pw.Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statCard(
                'Всего документов',
                '${rows.length}',
                regular,
                bold,
                PdfColors.blueGrey800,
              ),
              _statCard(
                'Просрочено',
                '${counts[TrafficStatus.overdue] ?? 0}',
                regular,
                bold,
                const PdfColor.fromInt(0xFFDC2626),
              ),
              _statCard(
                'Критично',
                '${counts[TrafficStatus.critical] ?? 0}',
                regular,
                bold,
                const PdfColor.fromInt(0xFFEA580C),
              ),
              _statCard(
                'Скоро истекают',
                '${counts[TrafficStatus.warning] ?? 0}',
                regular,
                bold,
                const PdfColor.fromInt(0xFFD97706),
              ),
              _statCard(
                'В работе',
                '${counts[TrafficStatus.inProgress] ?? 0}',
                regular,
                bold,
                const PdfColor.fromInt(0xFF2563EB),
              ),
              _statCard(
                'В норме',
                '${counts[TrafficStatus.ok] ?? 0}',
                regular,
                bold,
                const PdfColor.fromInt(0xFF16A34A),
              ),
              _statCard(
                'Бюджет продлений',
                XlsxExporter.formatCurrencyTotals(totalBudgets),
                regular,
                bold,
                PdfColors.teal800,
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Table(
            columnWidths: const {
              0: pw.FixedColumnWidth(66),
              1: pw.FlexColumnWidth(2.4),
              2: pw.FixedColumnWidth(74),
              3: pw.FixedColumnWidth(56),
              4: pw.FixedColumnWidth(56),
              5: pw.FlexColumnWidth(1.25),
              6: pw.FlexColumnWidth(1.15),
              7: pw.FixedColumnWidth(54),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(
                  color: PdfColors.blueGrey800,
                ),
                children: [
                  _h('Статус', bold),
                  _h('Документ', bold),
                  _h('№ / категория', bold),
                  _h('Выдан', bold),
                  _h('Срок до', bold),
                  _h('Владелец', bold),
                  _h('Место оригинала', bold),
                  _h('Осталось', bold, right: true),
                ],
              ),
              for (var i = 0; i < sorted.length; i++)
                _row(sorted[i], i.isEven, regular, bold),
              if (sorted.isEmpty)
                pw.TableRow(
                  children: [
                    _c('—', regular),
                    _c('Нет документов для отчёта', regular),
                    _c('', regular),
                    _c('', regular),
                    _c('', regular),
                    _c('', regular),
                    _c('', regular),
                    _c('', regular),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'Легенда: просрочено — красный, критично — оранжевый, скоро истекают / пора подавать — жёлтый, в работе — синий, в норме — зелёный, архив/исполнено — серый.',
            style: pw.TextStyle(
              font: regular,
              fontSize: 7.5,
              color: PdfColors.blueGrey500,
            ),
          ),
        ],
      ),
    );
    return Uint8List.fromList(await pdf.save());
  }

  static pw.Widget _statCard(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold,
    PdfColor color,
  ) => pw.Container(
    width: 104,
    padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
    decoration: pw.BoxDecoration(
      color: PdfColors.blueGrey50,
      borderRadius: pw.BorderRadius.circular(4),
      border: pw.Border.all(color: PdfColors.blueGrey100),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label.toUpperCase(),
          style: pw.TextStyle(
            font: regular,
            fontSize: 5.8,
            letterSpacing: 0.4,
            color: PdfColors.blueGrey500,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          value,
          style: pw.TextStyle(font: bold, fontSize: 13, color: color),
        ),
      ],
    ),
  );

  static pw.TableRow _row(
    ReportDocumentRow r,
    bool shaded,
    pw.Font regular,
    pw.Font bold,
  ) {
    final bg = PdfColor.fromInt(0xFF000000 | r.status.color.toARGB32());
    final lightBg = PdfColor.fromInt(
      0xFF000000 | _lighten(r.status.color.toARGB32(), 0.82),
    );
    return pw.TableRow(
      decoration: pw.BoxDecoration(
        color: shaded ? PdfColors.blueGrey50 : PdfColors.white,
      ),
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.all(3),
          child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            decoration: pw.BoxDecoration(
              color: lightBg,
              borderRadius: pw.BorderRadius.circular(3),
            ),
            child: pw.Text(
              r.status.shortLabelRu,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: bold,
                fontSize: 6.6,
                color: _darkTextFor(r.status) ? PdfColors.blueGrey900 : bg,
              ),
            ),
          ),
        ),
        _c(r.title, regular, bold: true, boldFont: bold),
        _c(
          [r.docNumber, r.category].where((e) => e.isNotEmpty).join(' · '),
          regular,
        ),
        _c(formatDate(r.issueDate), regular),
        _c(formatDate(r.dueDate), regular),
        _c(r.ownerName, regular),
        _c(r.physicalLocation, regular),
        _c(r.daysLeft == null ? '—' : '${r.daysLeft}', regular, right: true),
      ],
    );
  }

  static bool _darkTextFor(TrafficStatus s) =>
      s == TrafficStatus.warning ||
      s == TrafficStatus.ok ||
      s == TrafficStatus.archived ||
      s == TrafficStatus.done;

  static int _lighten(int argb, double amount) {
    int mix(int channel) => (channel + (255 - channel) * amount).round();
    final r = mix((argb >> 16) & 0xFF);
    final g = mix((argb >> 8) & 0xFF);
    final b = mix(argb & 0xFF);
    return (0xFF << 24) | (r << 16) | (g << 8) | b;
  }

  static pw.Widget _h(String text, pw.Font bold, {bool right = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        child: pw.Text(
          text,
          textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
          style: pw.TextStyle(
            font: bold,
            fontSize: 7.3,
            color: PdfColors.white,
          ),
        ),
      );

  static pw.Widget _c(
    String text,
    pw.Font regular, {
    bool right = false,
    bool bold = false,
    pw.Font? boldFont,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
    child: pw.Text(
      text.isEmpty ? '—' : text,
      textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(
        font: bold && boldFont != null ? boldFont : regular,
        fontSize: 7.4,
        color: PdfColors.blueGrey900,
      ),
    ),
  );
}
