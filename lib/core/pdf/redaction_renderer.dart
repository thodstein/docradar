import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'bundle_models.dart';

/// Safe Redaction: burns black rectangles into page pixels and re-encodes the
/// page. The original encrypted attachment is never modified. Because export
/// embeds only the resulting raster image, hidden text cannot be selected or
/// extracted from the PDF layer.
class RedactionRenderer {
  const RedactionRenderer();

  /// Returns JPEG bytes with all [zones] permanently painted black.
  static Uint8List burn(Uint8List imageBytes, List<NormalizedRect> zones, {int quality = 88}) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw const BundleExportException('Не удалось декодировать изображение страницы для цензуры.');
    }
    final image = img.bakeOrientation(decoded);
    return burnImage(image, zones, quality: quality);
  }

  /// In-place pixel burn on a decoded image, then JPEG encode.
  static Uint8List burnImage(img.Image image, List<NormalizedRect> zones, {int quality = 88}) {
    final copy = img.Image.from(image);
    final black = img.ColorRgb8(0, 0, 0);
    for (final raw in zones) {
      final z = raw.clamp();
      if (z.width <= 0 || z.height <= 0) continue;
      final x1 = (z.left * copy.width).floor().clamp(0, copy.width - 1);
      final y1 = (z.top * copy.height).floor().clamp(0, copy.height - 1);
      final x2 = ((z.left + z.width) * copy.width).ceil().clamp(x1 + 1, copy.width);
      final y2 = ((z.top + z.height) * copy.height).ceil().clamp(y1 + 1, copy.height);
      img.fillRect(copy, x1: x1, y1: y1, x2: x2 - 1, y2: y2 - 1, color: black);
    }
    return Uint8List.fromList(img.encodeJpg(copy, quality: quality));
  }

  /// Convenience check used by tests and preview: fraction of black pixels in
  /// the zone after burning.
  static double blackFraction(Uint8List jpegBytes, NormalizedRect zone) {
    final image = img.decodeImage(jpegBytes);
    if (image == null) return 0;
    final z = zone.clamp();
    final x1 = (z.left * image.width).floor().clamp(0, image.width - 1);
    final y1 = (z.top * image.height).floor().clamp(0, image.height - 1);
    final x2 = ((z.left + z.width) * image.width).ceil().clamp(x1 + 1, image.width);
    final y2 = ((z.top + z.height) * image.height).ceil().clamp(y1 + 1, image.height);
    var black = 0;
    var total = 0;
    for (var y = y1; y < y2; y++) {
      for (var x = x1; x < x2; x++) {
        final p = image.getPixel(x, y);
        total++;
        if (p.r < 12 && p.g < 12 && p.b < 12) black++;
      }
    }
    return total == 0 ? 0 : black / total;
  }
}
