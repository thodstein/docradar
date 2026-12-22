import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../../crypto/blob_store.dart';

/// Offline rendering of a single heavy PDF/image page to WebP for on-demand
/// mobile preview (GET /api/v1/blobs/{uuid}/page/{n}).
class PagePreviewService {
  const PagePreviewService._();

  static const int maxBytesDefault = 250 * 1024;

  /// Renders [pageIndex] (0-based) of a PDF from a decrypted blob. Destination
  /// is WebP (lossy); quality/size loop keeps the result under [maxBytes].
  static Future<Uint8List?> renderPdfPage(
    Uint8List pdfBytes, {
    required int pageIndex,
    int dpi = 120,
    String format = 'webp',
    int maxBytes = maxBytesDefault,
  }) async {
    PdfDocument? doc;
    PdfImage? rendered;
    try {
      doc = await PdfDocument.openData(pdfBytes);
      if (pageIndex < 0 || pageIndex >= doc.pages.length) return null;
      final page = doc.pages[pageIndex];
      final scale = dpi / 72.0;
      var w = page.width * scale;
      var h = page.height * scale;
      final down = math.min(1.0, math.min(2400.0 / w, 3200.0 / h));
      w *= down;
      h *= down;
      rendered = await page.render(fullWidth: w, fullHeight: h);
      if (rendered == null) return null;
      final image = img.Image.fromBytes(
        width: rendered.width,
        height: rendered.height,
        bytes: rendered.pixels.buffer,
        bytesOffset: rendered.pixels.offsetInBytes,
        order: img.ChannelOrder.bgra,
      );
      final jpg = Uint8List.fromList(img.encodeJpg(image, quality: 88));
      final bytes = await Isolate.run(
        () => encodeForPreview(jpg, format: format, maxBytes: maxBytes),
      );
      if (bytes != null) return bytes;
      final fallback = _encodeImage(image, format, 55);
      return fallback.length <= maxBytes ? fallback : null;
    } catch (_) {
      return null;
    } finally {
      rendered?.dispose();
      await doc?.dispose();
    }
  }

  static Future<Uint8List?> renderImagePage(
    Uint8List imageBytes, {
    int dpi = 120,
    String format = 'webp',
    int maxBytes = maxBytesDefault,
  }) async {
    try {
      final decoded = img.decodeImage(imageBytes);
      if (decoded == null) return null;
      final oriented = img.bakeOrientation(decoded);
      return await Isolate.run(
        () => encodeForPreview(
          Uint8List.fromList(img.encodeJpg(oriented, quality: 88)),
          format: format,
          maxBytes: maxBytes,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// Decrypts [blobUuid] in memory and renders a single page preview. Temporary
  /// files are never created (blob bytes are decrypted directly in RAM).
  static Future<Uint8List?> renderBlobPage({
    required BlobStore blobs,
    required Uint8List dek,
    required String blobUuid,
    required String filename,
    required String mimeType,
    required int pageIndex,
    int dpi = 120,
    String format = 'webp',
    int maxBytes = maxBytesDefault,
  }) async {
    if (!blobs.exists(blobUuid)) return null;
    final plain = await blobs.decryptBytes(blobUuid, dek);
    final lower = filename.toLowerCase();
    final isPdf = mimeType == 'application/pdf' || lower.endsWith('.pdf');
    if (isPdf) {
      return renderPdfPage(
        plain,
        pageIndex: pageIndex,
        dpi: dpi,
        format: format,
        maxBytes: maxBytes,
      );
    }
    if (pageIndex != 0) return null;
    return renderImagePage(plain, dpi: dpi, format: format, maxBytes: maxBytes);
  }

  static Uint8List? encodeForPreview(
    Uint8List jpegBytes, {
    String format = 'webp',
    int maxBytes = maxBytesDefault,
  }) {
    final decoded = img.decodeImage(jpegBytes);
    if (decoded == null) return null;
    var working = decoded;
    var width = math.min(decoded.width, 1400);
    if (working.width > width) {
      working = img.copyResize(
        working,
        width: width,
        interpolation: img.Interpolation.average,
      );
    }
    var quality = 78;
    for (var i = 0; i < 10; i++) {
      final out = _encodeImage(working, format, quality);
      if (out.length <= maxBytes) return out;
      if (quality > 35) {
        quality -= 10;
      } else {
        final next = math.max(240, (working.width * 0.78).round());
        working = img.copyResize(
          working,
          width: next,
          interpolation: img.Interpolation.average,
        );
      }
    }
    return null;
  }

  static Uint8List _encodeImage(img.Image image, String format, int quality) {
    if (format.toLowerCase() == 'jpeg' || format.toLowerCase() == 'jpg') {
      return Uint8List.fromList(img.encodeJpg(image, quality: quality));
    }
    if (format.toLowerCase() == 'png') {
      return Uint8List.fromList(img.encodePng(image));
    }
    return Uint8List.fromList(
      img.encodeWebP(image, lossless: false, quality: quality, method: 4),
    );
  }
}
