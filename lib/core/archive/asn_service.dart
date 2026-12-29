import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../database/app_database.dart';

/// Archive Serial Number (ASN) manager & QR separator generator inspired by
/// `paperless-ngx` (TZ v2.0 §6 / P4).
class AsnService {
  const AsnService._();

  static const String separatorPrefix = 'DOCRADAR:SEPARATOR';
  static const String asnPrefix = 'DOCRADAR:ASN:';

  static String formatAsn(int number) =>
      'ASN-${number.toString().padLeft(4, '0')}';

  static bool isSeparatorQr(String? raw) {
    if (raw == null) return false;
    final norm = raw.trim().toUpperCase();
    return norm.startsWith(separatorPrefix) || norm.startsWith(asnPrefix);
  }

  static int? parseAsnFromQr(String? raw) {
    if (raw == null) return null;
    final norm = raw.trim().toUpperCase();
    if (!norm.startsWith(asnPrefix)) return null;
    return int.tryParse(norm.substring(asnPrefix.length).trim());
  }

  /// Splits a sequence of scanned pages into separate document batches whenever
  /// a QR separator page is encountered.
  static List<List<T>> splitBatchBySeparators<T>(
    List<T> pages,
    bool Function(T page) isSeparator,
  ) {
    final batches = <List<T>>[];
    var current = <T>[];
    for (final page in pages) {
      if (isSeparator(page)) {
        if (current.isNotEmpty) {
          batches.add(current);
          current = <T>[];
        }
      } else {
        current.add(page);
      }
    }
    if (current.isNotEmpty) batches.add(current);
    return batches;
  }

  static Future<int> nextAsn(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT MAX(asn_number) AS max_asn FROM documents')
        .getSingle();
    final maxVal = (row.data['max_asn'] as num?)?.toInt() ?? 0;
    return maxVal + 1;
  }

  static Future<int> assignNextAsn(AppDatabase db, String documentId) async {
    return db.transaction(() async {
      final existing = await (db.select(db.documents)
            ..where((t) => t.id.equals(documentId)))
          .getSingleOrNull();
      if (existing?.asnNumber != null) return existing!.asnNumber!;
      final assigned = await nextAsn(db);
      await (db.update(db.documents)..where((t) => t.id.equals(documentId)))
          .write(DocumentsCompanion(asnNumber: d.Value(assigned)));
      return assigned;
    });
  }

  /// Generates printable A4 QR separator sheet(s) for batch scanning.
  static Future<Uint8List> buildQrSeparatorPdf({
    Uint8List? ttfFontBytes,
    int? startAsn,
    int count = 1,
  }) async {
    pw.Font? font;
    if (ttfFontBytes != null && ttfFontBytes.isNotEmpty) {
      try {
        font = pw.Font.ttf(ByteData.sublistView(ttfFontBytes));
      } catch (_) {
        font = null;
      }
    }
    final safeCount = count.clamp(1, 50);
    final pdf = pw.Document(
      author: 'DocRadar',
      title: 'QR-разделители сканов',
      compress: true,
    );
    for (var i = 0; i < safeCount; i++) {
      final asn = startAsn == null ? null : startAsn + i;
      final qrData = asn == null
          ? separatorPrefix
          : '$asnPrefix${asn.toString().padLeft(4, '0')}';
      final label = asn == null
          ? 'РАЗДЕЛИТЕЛЬ ПАКЕТА СКАНОВ'
          : 'ЛИСТ-РАЗДЕЛИТЕЛЬ · ${formatAsn(asn)}';
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Center(
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                pw.Text(
                  label,
                  style: pw.TextStyle(
                    font: font,
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 16),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: qrData,
                  width: 220,
                  height: 220,
                ),
                pw.SizedBox(height: 16),
                pw.Text(
                  qrData,
                  style: pw.TextStyle(font: font, fontSize: 13),
                ),
                pw.SizedBox(height: 10),
                pw.Text(
                  'Вставьте этот лист между документами при потоковом сканировании.',
                  style: pw.TextStyle(
                    font: font,
                    fontSize: 11,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Uint8List.fromList(await pdf.save());
  }
}
