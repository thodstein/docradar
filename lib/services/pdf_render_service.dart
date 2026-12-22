import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../core/pdf/bundle_models.dart';

/// Converts stored attachments (PDF / images) into raster pages using the
/// bundled pdfium (via pdfrx) and package:image.
///
/// Rasterization is deliberately done before any bundle export or redaction so
/// that no hidden text layer can survive into an exported PDF.
class PdfRenderService {
  const PdfRenderService._();

  static Future<List<RasterPage>> rasterizePdfBytes(
    Uint8List bytes, {
    double dpi = 150,
    int jpegQuality = 85,
    int? maxPages,
    String sourceLabel = 'PDF',
    void Function(int done, int total)? onPage,
  }) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      final total = doc.pages.length;
      final count = maxPages == null ? total : math.min(maxPages, total);
      final pages = <RasterPage>[];
      final scale = dpi / 72.0;
      for (var i = 0; i < count; i++) {
        final page = doc.pages[i];
        var targetW = page.width * scale;
        var targetH = page.height * scale;
        final down = math.min(
          1.0,
          math.min(4200.0 / targetW, 5800.0 / targetH),
        );
        targetW *= down;
        targetH *= down;
        final rendered = await page.render(
          fullWidth: targetW,
          fullHeight: targetH,
        );
        if (rendered == null) continue;
        try {
          pages.add(
            encodeRendered(
              rendered,
              jpegQuality: jpegQuality,
              sourceLabel: '$sourceLabel · стр. ${i + 1}',
            ),
          );
        } finally {
          rendered.dispose();
        }
        onPage?.call(i + 1, count);
      }
      return pages;
    } finally {
      await doc.dispose();
    }
  }

  /// Renders at a lower DPI until the page fits into [maxBytes] (used by the
  /// heavy-bundle compression loop when pdfium raster access is in-memory).
  static Future<List<RasterPage>> rasterizePdfBytesCompressed(
    Uint8List bytes, {
    double dpi = 150,
    int jpegQuality = 85,
    int? maxBytes,
    String sourceLabel = 'PDF',
  }) async {
    var pages = await rasterizePdfBytes(
      bytes,
      dpi: dpi,
      jpegQuality: jpegQuality,
      sourceLabel: sourceLabel,
    );
    if (maxBytes == null) return pages;
    var currentDpi = dpi;
    var currentQuality = jpegQuality;
    var guard = 0;
    while (pages.fold<int>(0, (s, p) => s + p.imageBytes.length) > maxBytes &&
        guard < 4) {
      guard++;
      currentDpi = math.max<double>(72, currentDpi * 0.8);
      currentQuality = math.max(55, currentQuality - 8);
      pages = await rasterizePdfBytes(
        bytes,
        dpi: currentDpi,
        jpegQuality: currentQuality,
        sourceLabel: sourceLabel,
      );
    }
    return pages;
  }

  static RasterPage encodeRendered(
    PdfImage rendered, {
    int jpegQuality = 85,
    String sourceLabel = '',
  }) {
    final image = img.Image.fromBytes(
      width: rendered.width,
      height: rendered.height,
      bytes: rendered.pixels.buffer,
      bytesOffset: rendered.pixels.offsetInBytes,
      order: img.ChannelOrder.bgra,
    );
    final jpg = img.encodeJpg(image, quality: jpegQuality);
    return RasterPage(
      imageBytes: jpg,
      width: rendered.width,
      height: rendered.height,
      mimeType: 'image/jpeg',
      sourceLabel: sourceLabel,
    );
  }

  static bool isPdfMime(String mime, String filename) =>
      mime == 'application/pdf' || filename.toLowerCase().endsWith('.pdf');

  static bool isImageMime(String mime, String filename) {
    final lower = filename.toLowerCase();
    return mime.startsWith('image/') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.heic');
  }

  /// Converts an image file into a raster page. Images are normalized to JPEG
  /// (EXIF orientation is applied, unsupported formats are re-encoded).
  static Future<List<RasterPage>> rasterizeImageFile(
    File file, {
    int jpegQuality = 88,
    String sourceLabel = '',
  }) async {
    final bytes = await file.readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw FormatException(
        'Не удалось декодировать изображение: ${file.uri.pathSegments.last}',
      );
    }
    final oriented = img.bakeOrientation(decoded);
    final jpg = img.encodeJpg(oriented, quality: jpegQuality);
    final label = sourceLabel.isEmpty
        ? file.uri.pathSegments.last
        : sourceLabel;
    return [
      RasterPage(
        imageBytes: jpg,
        width: oriented.width,
        height: oriented.height,
        mimeType: 'image/jpeg',
        sourceLabel: label,
      ),
    ];
  }

  /// Rasterizes any supported attachment file into pages.
  static Future<List<RasterPage>> rasterizeFile(
    File file, {
    required String mimeType,
    required String filename,
    double dpi = 150,
    int jpegQuality = 85,
    int? maxBytes,
  }) async {
    if (isPdfMime(mimeType, filename)) {
      final bytes = await file.readAsBytes();
      return rasterizePdfBytesCompressed(
        bytes,
        dpi: dpi,
        jpegQuality: jpegQuality,
        maxBytes: maxBytes,
        sourceLabel: filename,
      );
    }
    if (isImageMime(mimeType, filename)) {
      return rasterizeImageFile(
        file,
        jpegQuality: jpegQuality,
        sourceLabel: filename,
      );
    }
    throw FormatException(
      'Формат «$filename» не поддерживается для вложения (PDF или изображение).',
    );
  }

  /// Maximum size of a stored preview thumbnail (spec: up to 30 KB JPEG).
  static const int maxThumbBytes = 30 * 1024;

  /// Builds a small JPEG preview of the first page / image (<= [maxThumbBytes]).
  /// Returns null when the file cannot be decoded (caller then stores no thumb).
  static Future<Uint8List?> thumbnailBytes(
    File file, {
    required String mimeType,
    required String filename,
  }) async {
    try {
      Uint8List? source;
      if (isPdfMime(mimeType, filename)) {
        final doc = await PdfDocument.openData(await file.readAsBytes());
        try {
          if (doc.pages.isEmpty) return null;
          final page = doc.pages.first;
          final scale = 300 / page.width;
          final rendered = await page.render(
            fullWidth: (page.width * scale).clamp(64.0, 420.0).toDouble(),
            fullHeight: (page.height * scale).clamp(64.0, 420.0).toDouble(),
          );
          if (rendered == null) return null;
          try {
            final image = img.Image.fromBytes(
              width: rendered.width,
              height: rendered.height,
              bytes: rendered.pixels.buffer,
              bytesOffset: rendered.pixels.offsetInBytes,
              order: img.ChannelOrder.bgra,
            );
            source = Uint8List.fromList(img.encodeJpg(image, quality: 68));
          } finally {
            rendered.dispose();
          }
        } finally {
          await doc.dispose();
        }
      } else if (isImageMime(mimeType, filename)) {
        final decoded = img.decodeImage(await file.readAsBytes());
        if (decoded == null) return null;
        final oriented = img.bakeOrientation(decoded);
        final resized = oriented.width > 360 || oriented.height > 360
            ? img.copyResize(
                oriented,
                width: oriented.width >= oriented.height ? 360 : null,
                height: oriented.height > oriented.width ? 360 : null,
                interpolation: img.Interpolation.average,
              )
            : oriented;
        source = Uint8List.fromList(img.encodeJpg(resized, quality: 70));
      } else {
        return null;
      }
      var bytes = source;
      var quality = 66;
      var guard = 0;
      while (bytes.length > maxThumbBytes && guard < 8) {
        guard++;
        final decoded = img.decodeImage(bytes);
        if (decoded == null) break;
        final nextWidth = math.max(48, (decoded.width * 0.78).round());
        final resized = img.copyResize(
          decoded,
          width: nextWidth,
          interpolation: img.Interpolation.average,
        );
        bytes = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
        quality = math.max(30, quality - 8);
      }
      return bytes.length <= maxThumbBytes ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Counts pages of a PDF byte buffer (0 if it cannot be opened).
  static Future<int> pdfPageCount(Uint8List bytes) async {
    try {
      final doc = await PdfDocument.openData(bytes);
      try {
        return doc.pages.length;
      } finally {
        await doc.dispose();
      }
    } catch (_) {
      return 0;
    }
  }
}
