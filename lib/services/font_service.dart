import 'package:flutter/services.dart' show rootBundle;

import '../core/pdf/pdf_bundle_builder.dart';

/// Loads the embedded Roboto TTF fonts (Cyrillic) used by every generated PDF,
/// QR label and report.
class FontService {
  FontService._();
  static BundleFonts? _cached;

  static Future<BundleFonts> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final regular = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
    final bold = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
    final fonts = BundleFonts(
      regular: regular.buffer.asUint8List(regular.offsetInBytes, regular.lengthInBytes),
      bold: bold.buffer.asUint8List(bold.offsetInBytes, bold.lengthInBytes),
    );
    _cached = fonts;
    return fonts;
  }
}
