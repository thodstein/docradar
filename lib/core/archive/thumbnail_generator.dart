import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../crypto/blob_store.dart';
import '../../services/pdf_render_service.dart';

/// Generates compressed WebP previews of the first page / image (<= 30 KB)
/// and encrypts them through [BlobStore.encryptBytes].
class ThumbnailGenerator {
  const ThumbnailGenerator._();

  static const int maxThumbBytes = 30 * 1024;
  static const int maxSide = 360;

  /// Returns WebP bytes <= [maxBytes] or null when the source cannot be
  /// decoded. Rendering reuses the offline pdfrx pipeline; transcoding runs in
  /// an isolate.
  static Future<Uint8List?> generateWebP(
    Uint8List sourceBytes, {
    required String mimeType,
    required String filename,
    int maxBytes = maxThumbBytes,
  }) async {
    final jpeg = await _firstPageJpeg(
      sourceBytes,
      mimeType: mimeType,
      filename: filename,
    );
    if (jpeg == null) return null;
    return Isolate.run(() => transcodeToWebP(jpeg, maxBytes: maxBytes));
  }

  static Future<Uint8List?> _firstPageJpeg(
    Uint8List sourceBytes, {
    required String mimeType,
    required String filename,
  }) async {
    try {
      if (PdfRenderService.isPdfMime(mimeType, filename)) {
        final doc = await PdfDocument.openData(sourceBytes);
        try {
          if (doc.pages.isEmpty) return null;
          final page = doc.pages.first;
          final scale = 320.0 / page.width;
          final rendered = await page.render(
            fullWidth: (page.width * scale).clamp(64.0, maxSide.toDouble()),
            fullHeight: (page.height * scale).clamp(64.0, maxSide.toDouble()),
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
            return Uint8List.fromList(img.encodeJpg(image, quality: 78));
          } finally {
            rendered.dispose();
          }
        } finally {
          await doc.dispose();
        }
      }
      if (PdfRenderService.isImageMime(mimeType, filename)) {
        final decoded = img.decodeImage(sourceBytes);
        if (decoded == null) return null;
        final oriented = img.bakeOrientation(decoded);
        final resized = _downscale(oriented, maxSide);
        return Uint8List.fromList(img.encodeJpg(resized, quality: 78));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Encrypts WebP thumbnail bytes with the vault DEK.
  static Future<StoredBlob?> encryptThumbnail(
    BlobStore blobs,
    Uint8List dek,
    Uint8List webpBytes,
  ) async {
    if (webpBytes.isEmpty) return null;
    return blobs.encryptBytes(webpBytes, dek);
  }

  /// Pure-Dart transcoder used by tests and by [generateWebP].
  static Uint8List? transcodeToWebP(
    Uint8List jpegBytes, {
    int maxBytes = maxThumbBytes,
  }) {
    final decoded = img.decodeImage(jpegBytes);
    if (decoded == null) return null;
    var working = _downscale(decoded, maxSide);
    var quality = 72;
    var guard = 0;
    while (guard < 12) {
      guard++;
      final bytes = img.encodeWebP(
        working,
        lossless: false,
        quality: quality,
        method: 4,
      );
      if (bytes.length <= maxBytes) return Uint8List.fromList(bytes);
      quality = (quality - 8).clamp(25, 85);
      if (guard >= 5) {
        final nextW = (working.width * 0.8).round().clamp(32, maxSide);
        working = img.copyResize(
          working,
          width: nextW,
          interpolation: img.Interpolation.average,
        );
      }
    }
    return null;
  }

  static img.Image _downscale(img.Image source, int maxSide) {
    final longest = source.width > source.height ? source.width : source.height;
    if (longest <= maxSide) return source;
    final ratio = maxSide / longest;
    return img.copyResize(
      source,
      width: (source.width * ratio).round().clamp(1, maxSide),
      height: (source.height * ratio).round().clamp(1, maxSide),
      interpolation: img.Interpolation.average,
    );
  }

  static bool isWebP(Uint8List bytes) =>
      bytes.length > 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
}
