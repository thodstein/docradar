import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils/dr_date.dart';
import 'pdf_bundle_builder.dart';

class QrLabelData {
  const QrLabelData({
    required this.uri,
    required this.title,
    this.subtitle = '',
    this.deadline,
    this.storageLocation = '',
  });

  /// e.g. `docradar://doc/<uuid>` or `docradar://dossier/<uuid>`.
  final String uri;
  final String title;
  final String subtitle;
  final DateTime? deadline;
  final String storageLocation;
}

/// Generates printable A4 sheets with four QR stickers (2×2) for paper folders.
/// Cyrillic text is rendered with the bundled Roboto TTF.
class QrLabelBuilder {
  const QrLabelBuilder._();

  static Future<Uint8List> buildSheet(QrLabelData data, BundleFonts fonts, {int copies = 4, DateTime? printedAt}) async {
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final pdf = pw.Document(title: 'QR-ярлык — ${data.title}', author: 'DocRadar', creator: 'DocRadar');
    final perPage = copies.clamp(1, 8);
    pdf.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(30),
      build: (context) => pw.Wrap(
        spacing: 14,
        runSpacing: 14,
        children: List.generate(perPage, (_) => _label(data, regular, bold)),
      ),
    ));
    return Uint8List.fromList(await pdf.save());
  }

  /// Builds one or more A4 pages with QR stickers for a whole selection of
  /// documents (2 stickers per row, wrapping across pages).
  static Future<Uint8List> buildBatchSheet(List<QrLabelData> items, BundleFonts fonts, {DateTime? printedAt}) async {
    if (items.isEmpty) throw ArgumentError('Нет документов для QR-ярлыков.');
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final pdf = pw.Document(title: 'QR-ярлыки DocRadar', author: 'DocRadar', creator: 'DocRadar');
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => [
        pw.Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final item in items)
              pw.SizedBox(width: 255, child: _label(item, regular, bold)),
          ],
        ),
      ],
    ));
    return Uint8List.fromList(await pdf.save());
  }

  static pw.Widget _label(QrLabelData data, pw.Font regular, pw.Font bold) {
    const width = 255.0;
    return pw.Container(
      width: width,
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.blueGrey300, width: 1),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('DOCRADAR', style: pw.TextStyle(font: bold, fontSize: 7, letterSpacing: 1.4, color: PdfColors.teal700)),
                pw.SizedBox(height: 4),
                pw.Text(
                  data.title.isEmpty ? 'Без названия' : data.title,
                  maxLines: 3,
                  overflow: pw.TextOverflow.clip,
                  style: pw.TextStyle(font: bold, fontSize: 11, color: PdfColors.blueGrey900),
                ),
                if (data.subtitle.isNotEmpty) ...[
                  pw.SizedBox(height: 3),
                  pw.Text(data.subtitle, style: pw.TextStyle(font: regular, fontSize: 8.5, color: PdfColors.blueGrey700)),
                ],
                if (data.deadline != null) ...[
                  pw.SizedBox(height: 5),
                  pw.Text('Срок: ${formatDate(data.deadline)}', style: pw.TextStyle(font: bold, fontSize: 8.5, color: PdfColors.red700)),
                ],
                if (data.storageLocation.isNotEmpty) ...[
                  pw.SizedBox(height: 3),
                  pw.Text(data.storageLocation, maxLines: 2, overflow: pw.TextOverflow.clip, style: pw.TextStyle(font: regular, fontSize: 7.5, color: PdfColors.blueGrey600)),
                ],
                pw.SizedBox(height: 6),
                pw.Text('Отсканируйте в DocRadar, чтобы открыть карточку', style: pw.TextStyle(font: regular, fontSize: 6.5, color: PdfColors.blueGrey500)),
              ],
            ),
          ),
          pw.SizedBox(width: 8),
          pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: data.uri,
            width: 88,
            height: 88,
            drawText: false,
            color: PdfColors.blueGrey900,
          ),
        ],
      ),
    );
  }
}
