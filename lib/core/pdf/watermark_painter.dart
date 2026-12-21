import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils/dr_date.dart';

/// Builds the diagonal semi-transparent watermark text and widget used by
/// generated PDFs and printed copies.
class WatermarkPainter {
  const WatermarkPainter();

  static String defaultCopyText({required String organ, DateTime? date}) =>
      'КОПИЯ. ТОЛЬКО ДЛЯ ПРЕДЪЯВЛЕНИЯ В ${organ.trim().isEmpty ? 'ОРГАН' : organ.trim().toUpperCase()} • ${formatDate(date ?? DateTime.now())}';

  /// A page-filling diagonal overlay. [font] must be a Cyrillic TTF.
  static pw.Widget overlay(String text, pw.Font font) {
    if (text.trim().isEmpty) return pw.SizedBox.shrink();
    return pw.Positioned.fill(
      child: pw.Center(
        child: pw.Transform.rotateBox(
          angle: -0.55,
          child: pw.Opacity(
            opacity: 0.16,
            child: pw.Text(
              text.toUpperCase(),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: font, fontSize: 30, color: PdfColors.grey700, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ),
      ),
    );
  }
}
