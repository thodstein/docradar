import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// A page captured by the built-in document scanner.
class ScanPageResult {
  const ScanPageResult({required this.bytes, required this.width, required this.height});
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Offline multi-page document scanner pipeline (Android/desktop):
/// camera/gallery captures are normalized (EXIF orientation), optionally
/// converted to a high-contrast "Ч/Б документ" look and assembled into a
/// single A4 PDF. All heavy image work runs in a background isolate.
class DocumentScannerService {
  static const int maxCapturedDimension = 3000;
  static const double defaultDpi = 144;

  /// Filters one captured page. With [blackWhite] the image is converted to
  /// an adaptive-threshold monochrome scan; otherwise it is normalized to a
  /// crisp high-contrast colour document.
  Future<ScanPageResult> processPage(Uint8List source, {bool blackWhite = true}) {
    return Isolate.run(() => _processPageSync(source, blackWhite));
  }

  static ScanPageResult _processPageSync(Uint8List source, bool blackWhite) {
    final decoded = img.decodeImage(source);
    if (decoded == null) {
      return ScanPageResult(bytes: source, width: 0, height: 0);
    }
    var image = img.bakeOrientation(decoded);
    if (image.width > maxCapturedDimension || image.height > maxCapturedDimension) {
      final ratio = maxCapturedDimension / (image.width > image.height ? image.width : image.height);
      image = img.copyResize(
        image,
        width: (image.width * ratio).round().clamp(1, maxCapturedDimension),
        height: (image.height * ratio).round().clamp(1, maxCapturedDimension),
        interpolation: img.Interpolation.average,
      );
    }
    final out = blackWhite ? applyScanFilter(image) : _enhanceColor(image);
    final bytes = Uint8List.fromList(img.encodeJpg(out, quality: 88));
    return ScanPageResult(bytes: bytes, width: out.width, height: out.height);
  }

  /// Pure image filter used by the scanner and unit tests: grayscale +
  /// contrast normalisation + adaptive threshold (Otsu-like) producing a
  /// clean black-on-white document look.
  static img.Image applyScanFilter(img.Image source) {
    final w = source.width;
    final h = source.height;
    final gray = Uint8List(w * h);
    var minL = 255;
    var maxL = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = source.getPixel(x, y);
        final lum = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round().clamp(0, 255);
        gray[y * w + x] = lum;
        if (lum < minL) minL = lum;
        if (lum > maxL) maxL = lum;
      }
    }
    // Normalize contrast between the 2nd and 98th percentile approximated by
    // min/max, then threshold around the global mean shifted slightly darker.
    var sum = 0;
    for (final v in gray) {
      sum += v;
    }
    final mean = gray.isEmpty ? 128.0 : sum / gray.length;
    final range = (maxL - minL).clamp(1, 255);
    final threshold = (minL + range * 0.58).clamp(70.0, 200.0);
    final adaptive = ((mean + threshold) / 2).clamp(60.0, 210.0);
    final out = img.Image(width: w, height: h, numChannels: 3);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = gray[y * w + x];
        final normalized = ((v - minL) * 255 / range).clamp(0, 255);
        final bw = normalized < adaptive ? 0 : 255;
        out.setPixelRgb(x, y, bw, bw, bw);
      }
    }
    return out;
  }

  static img.Image _enhanceColor(img.Image source) {
    // Slight contrast boost while keeping colours recognisable.
    return img.adjustColor(source, contrast: 1.08, saturation: 0.95);
  }

  /// Rotates a page 90° clockwise (re-encoded JPEG).
  Future<ScanPageResult> rotatePage(Uint8List source) {
    return Isolate.run(() {
      final decoded = img.decodeImage(source);
      if (decoded == null) return ScanPageResult(bytes: source, width: 0, height: 0);
      final rotated = img.copyRotate(decoded, angle: 90);
      return ScanPageResult(
        bytes: Uint8List.fromList(img.encodeJpg(rotated, quality: 88)),
        width: rotated.width,
        height: rotated.height,
      );
    });
  }

  /// Builds a single A4 PDF from filtered JPEG/PNG pages. Runs in an isolate.
  Future<Uint8List> buildPdf(List<Uint8List> pageBytes) {
    if (pageBytes.isEmpty) throw ArgumentError('Нет страниц для PDF.');
    final copy = [for (final b in pageBytes) Uint8List.fromList(b)];
    return Isolate.run(() => _buildPdfSync(copy));
  }

  static Future<Uint8List> _buildPdfSync(List<Uint8List> pages) async {
    final pdf = pw.Document(
      author: 'DocRadar',
      creator: 'DocRadar',
      title: 'Скан документа',
      compress: true,
    );
    for (final bytes in pages) {
      final decoded = img.decodeImage(bytes);
      final landscape = decoded != null && decoded.width > decoded.height;
      pdf.addPage(pw.Page(
        pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(12),
        build: (context) => pw.Center(
          child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
        ),
      ));
    }
    return Uint8List.fromList(await pdf.save());
  }
}
