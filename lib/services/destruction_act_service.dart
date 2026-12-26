import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/dr_date.dart';
import '../data/models.dart';

/// Generates a printable Russian «Акт о выделении к уничтожению документов,
/// не подлежащих хранению» in PDF (with Cyrillic Roboto font) and CSV.
class DestructionActService {
  const DestructionActService._();

  static Future<Uint8List> buildPdf(
    List<DocumentView> docs, {
    Uint8List? ttfFontBytes,
    String organization = 'Организация',
    String actNumber = '1',
    DateTime? date,
  }) async {
    final dt = date ?? DateTime.now();
    pw.Font? font;
    if (ttfFontBytes != null && ttfFontBytes.isNotEmpty) {
      try {
        font = pw.Font.ttf(ByteData.sublistView(ttfFontBytes));
      } catch (_) {
        font = null;
      }
    }
    final baseStyle = pw.TextStyle(font: font, fontSize: 9);
    final boldStyle = pw.TextStyle(
      font: font,
      fontSize: 9,
      fontWeight: pw.FontWeight.bold,
    );
    final titleStyle = pw.TextStyle(
      font: font,
      fontSize: 13,
      fontWeight: pw.FontWeight.bold,
    );

    final pdf = pw.Document(
      author: 'DocRadar',
      title: 'Акт об уничтожении документов № $actNumber',
      compress: true,
    );
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(organization, style: boldStyle),
          pw.SizedBox(height: 6),
          pw.Text(
            'АКТ № $actNumber от ${formatDate(dt)}\n'
            'о выделении к уничтожению документов, не подлежащих хранению',
            style: titleStyle,
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'На основании истечения установленных сроков хранения комиссия отобрала к уничтожению следующие документы (всего позиций: ${docs.length}):',
            style: baseStyle,
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: const [
              '№',
              'Наименование документа',
              'Номер',
              'Дата выдачи',
              'Срок хранения до',
              'Место оригинала',
            ],
            data: [
              for (var i = 0; i < docs.length; i++)
                [
                  '${i + 1}',
                  docs[i].doc.title,
                  docs[i].doc.docNumber ?? '—',
                  docs[i].doc.issueDate != null
                      ? formatDate(msToDate(docs[i].doc.issueDate))
                      : '—',
                  docs[i].doc.retentionUntil != null
                      ? formatDate(msToDate(docs[i].doc.retentionUntil))
                      : '—',
                  docs[i].doc.physicalLocation ?? '—',
                ],
            ],
            headerStyle: boldStyle,
            cellStyle: baseStyle,
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            'Итого к уничтожению: ${docs.length} ед. хранения.\n\n'
            'Председатель комиссии: ___________________ / ___________________ /\n'
            'Члены комиссии:        ___________________ / ___________________ /\n'
            '                       ___________________ / ___________________ /',
            style: baseStyle,
          ),
        ],
      ),
    );
    return Uint8List.fromList(await pdf.save());
  }

  static String buildCsv(List<DocumentView> docs) {
    final rows = <List<dynamic>>[
      [
        '№',
        'Наименование',
        'Номер',
        'Дата выдачи',
        'Срок хранения до',
        'Место оригинала',
      ],
      for (var i = 0; i < docs.length; i++)
        [
          i + 1,
          docs[i].doc.title,
          docs[i].doc.docNumber ?? '',
          docs[i].doc.issueDate != null
              ? formatDate(msToDate(docs[i].doc.issueDate))
              : '',
          docs[i].doc.retentionUntil != null
              ? formatDate(msToDate(docs[i].doc.retentionUntil))
              : '',
          docs[i].doc.physicalLocation ?? '',
        ],
    ];
    final b = StringBuffer('\uFEFF');
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    for (final row in rows) {
      b.writeln(row.map((cell) => esc(cell.toString())).join(';'));
    }
    return b.toString();
  }
}
