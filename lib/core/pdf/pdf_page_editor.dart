import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'bundle_models.dart';
import 'pdf_bundle_builder.dart';

/// Editable page model for the built-in PDF/scan mini-editor. Every operation
/// works on immutable raster pages; the final PDF is rebuilt and re-encrypted
/// by the repository, updating `ocr_status = 'pending'`.
class EditablePage {
  const EditablePage({required this.page, this.rotationQuarterTurns = 0});
  final RasterPage page;
  final int rotationQuarterTurns; // 0..3 clockwise

  EditablePage rotated() => EditablePage(page: page, rotationQuarterTurns: (rotationQuarterTurns + 1) % 4);
  EditablePage withPage(RasterPage next) => EditablePage(page: next, rotationQuarterTurns: rotationQuarterTurns);
}

class PdfPageEditor {
  const PdfPageEditor._();

  static List<EditablePage> rotatePage(List<EditablePage> pages, int index) {
    final copy = [...pages];
    copy[index] = copy[index].rotated();
    return copy;
  }

  static List<EditablePage> reorder(List<EditablePage> pages, int oldIndex, int newIndex) {
    final copy = [...pages];
    final item = copy.removeAt(oldIndex);
    copy.insert(newIndex.clamp(0, copy.length), item);
    return copy;
  }

  static List<EditablePage> removePage(List<EditablePage> pages, int index) {
    final copy = [...pages];
    if (copy.length > 1) copy.removeAt(index);
    return copy;
  }

  static List<EditablePage> appendPages(List<EditablePage> pages, List<RasterPage> added) =>
      [...pages, ...added.map((p) => EditablePage(page: p))];

  /// Materializes rotations into pixels and builds a PDF with one page per
  /// image. Re-running OCR after saving is the caller's responsibility.
  static Future<Uint8List> buildPdf(List<EditablePage> pages, BundleFonts fonts) async {
    final pdf = pw.Document(author: 'DocRadar', creator: 'DocRadar', compress: true);
    for (final entry in pages) {
      final rotated = _rotateBytes(entry.page.imageBytes, entry.rotationQuarterTurns);
      final portrait = entry.rotationQuarterTurns.isEven
          ? entry.page.height >= entry.page.width
          : entry.page.width >= entry.page.height;
      pdf.addPage(pw.Page(
        pageFormat: portrait ? PdfPageFormat.a4 : PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(18),
        build: (context) => pw.Center(child: pw.Image(pw.MemoryImage(rotated), fit: pw.BoxFit.contain)),
      ));
    }
    return Uint8List.fromList(await pdf.save());
  }

  static Uint8List _rotateBytes(Uint8List bytes, int quarterTurns) {
    if (quarterTurns % 4 == 0) return bytes;
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    var out = decoded;
    for (var i = 0; i < quarterTurns % 4; i++) {
      out = img.copyRotate(out, angle: 90);
    }
    return Uint8List.fromList(img.encodeJpg(out, quality: 90));
  }
}
