import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/ocr/scan_filters.dart';

/// PDF compression presets offered before saving a scan.
enum ScanPdfPreset { compact, standard, archive }

extension ScanPdfPresetX on ScanPdfPreset {
  String get labelRu => switch (this) {
    ScanPdfPreset.compact => 'Компактный',
    ScanPdfPreset.standard => 'Стандарт',
    ScanPdfPreset.archive => 'Архив 300 dpi',
  };

  int get maxDimension => switch (this) {
    ScanPdfPreset.compact => 1800,
    ScanPdfPreset.standard => 2480,
    ScanPdfPreset.archive => 3508,
  };

  int get jpegQuality => switch (this) {
    ScanPdfPreset.compact => 72,
    ScanPdfPreset.standard => 85,
    ScanPdfPreset.archive => 92,
  };
}

/// A processed page captured by the built-in document scanner.
class ScanPageResult {
  const ScanPageResult({
    required this.bytes,
    required this.width,
    required this.height,
    this.previewBytes,
  });

  final Uint8List bytes;
  final int width;
  final int height;

  /// Small JPEG (longest side <= [DocumentScannerService.previewMaxDimension])
  /// used by the page grid so full-resolution images are not decoded there.
  final Uint8List? previewBytes;

  bool get isValid => width > 0 && height > 0;
}

/// Options for rendering a single scan page non-destructively from its
/// stored original bytes.
class ScanPageOptions {
  const ScanPageOptions({
    this.filter = ScanFilterMode.bw,
    this.autoCrop = true,
    this.autoStraighten = true,
    this.quarterTurns = 0,
    this.crop,
    this.perspective,
    this.maxDimension = DocumentScannerService.maxCapturedDimension,
    this.jpegQuality = 90,
  });

  final ScanFilterMode filter;
  final bool autoCrop;
  final bool autoStraighten;

  /// Clockwise rotation in quarter turns (0..3).
  final int quarterTurns;

  /// Manual crop applied after the filter (normalized to processed page).
  final ScanCrop? crop;

  /// Optional four-corner perspective correction (normalized to the oriented
  /// and rotated source page, applied before deskew/auto-crop).
  final ScanQuad? perspective;

  final int maxDimension;
  final int jpegQuality;

  int get normalizedQuarterTurns => ((quarterTurns % 4) + 4) % 4;

  ScanPageOptions copyWith({
    ScanFilterMode? filter,
    bool? autoCrop,
    bool? autoStraighten,
    int? quarterTurns,
    ScanCrop? crop,
    bool clearCrop = false,
    ScanQuad? perspective,
    bool clearPerspective = false,
    int? maxDimension,
    int? jpegQuality,
  }) => ScanPageOptions(
    filter: filter ?? this.filter,
    autoCrop: autoCrop ?? this.autoCrop,
    autoStraighten: autoStraighten ?? this.autoStraighten,
    quarterTurns: quarterTurns ?? this.quarterTurns,
    crop: clearCrop ? null : (crop ?? this.crop),
    perspective: clearPerspective ? null : (perspective ?? this.perspective),
    maxDimension: maxDimension ?? this.maxDimension,
    jpegQuality: jpegQuality ?? this.jpegQuality,
  );
}

/// Stored original + current filtered rendering of a captured page.
class ScanPreparedPage {
  const ScanPreparedPage({required this.original, required this.rendered});
  final ScanPageResult original;
  final ScanPageResult rendered;
}

/// Offline multi-page document scanner pipeline (Android/desktop):
/// camera/gallery captures are normalized (EXIF orientation), optionally
/// straightened, auto-cropped and converted with a selected filter
/// (adaptive "Ч/Б документ", gray, colour or original) then assembled into a
/// single A4 PDF. All heavy image work runs in a background isolate.
class DocumentScannerService {
  static const int maxCapturedDimension = ScanFilters.defaultMaxDimension;
  static const double defaultDpi = 144;
  static const int previewMaxDimension = 420;

  static const Set<String> supportedImageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'bmp',
    'tif',
    'tiff',
    'gif',
  };

  /// Whether [filename] has an extension decodable by the bundled `image`
  /// package (HEIC/HEIF/PDF are deliberately excluded from the scanner).
  static bool isSupportedImageFilename(String filename) {
    final ext = p.extension(filename).replaceFirst('.', '').toLowerCase();
    return supportedImageExtensions.contains(ext);
  }

  /// Decides whether a picked source file may be deleted after reading.
  ///
  /// Camera captures are app-owned copies. Gallery/file picks on desktop are
  /// real user files and must never be deleted; only cached copies inside the
  /// app's temporary directory may be cleaned up on mobile.
  static bool shouldDeletePickedSource({
    required String path,
    required String? appCacheRoot,
    required bool fromCamera,
    bool allowCacheCleanup = true,
  }) {
    if (fromCamera) return true;
    if (!allowCacheCleanup) return false;
    if (path.trim().isEmpty || appCacheRoot == null || appCacheRoot.isEmpty) {
      return false;
    }
    final target = p.normalize(p.absolute(path));
    final root = p.normalize(p.absolute(appCacheRoot));
    if (target == root) return false;
    return p.isWithin(root, target);
  }

  /// Normalizes a capture to an EXIF-oriented, downscaled JPEG that serves as
  /// the non-destructive original for later filter/rotation/crop edits.
  Future<ScanPageResult> normalizeOriginal(
    Uint8List source, {
    int maxDimension = maxCapturedDimension,
    int jpegQuality = 95,
  }) {
    return Isolate.run(() {
      final decoded = img.decodeImage(source);
      if (decoded == null) {
        throw const FormatException('Не удалось декодировать изображение.');
      }
      final normalized = ScanFilters.orientAndResize(
        decoded,
        maxDimension: maxDimension,
      );
      final bytes = Uint8List.fromList(
        img.encodeJpg(normalized, quality: jpegQuality.clamp(70, 98)),
      );
      return ScanPageResult(
        bytes: bytes,
        width: normalized.width,
        height: normalized.height,
      );
    });
  }

  /// Normalizes an original and renders it with [options] in a single
  /// isolate pass (used when adding a page).
  Future<ScanPreparedPage> preparePage(
    Uint8List source, {
    ScanPageOptions options = const ScanPageOptions(),
  }) {
    return Isolate.run(() => _preparePageSync(source, options));
  }

  static ScanPreparedPage _preparePageSync(
    Uint8List source,
    ScanPageOptions options,
  ) {
    final decoded = img.decodeImage(source);
    if (decoded == null) {
      throw const FormatException('Не удалось декодировать изображение.');
    }
    final normalized = ScanFilters.orientAndResize(
      decoded,
      maxDimension: options.maxDimension,
    );
    final originalBytes = Uint8List.fromList(
      img.encodeJpg(normalized, quality: 95),
    );
    final out = _finishPipeline(normalized, options);
    final renderedBytes = Uint8List.fromList(
      img.encodeJpg(out, quality: options.jpegQuality.clamp(50, 98)),
    );
    return ScanPreparedPage(
      original: ScanPageResult(
        bytes: originalBytes,
        width: normalized.width,
        height: normalized.height,
      ),
      rendered: ScanPageResult(
        bytes: renderedBytes,
        width: out.width,
        height: out.height,
        previewBytes: _encodePreview(out),
      ),
    );
  }

  /// Re-renders a stored original with [options] (non-destructive).
  Future<ScanPageResult> renderPage(
    Uint8List source, {
    ScanPageOptions options = const ScanPageOptions(),
  }) {
    return Isolate.run(() => _renderPageSync(source, options));
  }

  static ScanPageResult _renderPageSync(
    Uint8List source,
    ScanPageOptions options,
  ) {
    final decoded = img.decodeImage(source);
    if (decoded == null) {
      throw const FormatException('Не удалось декодировать изображение.');
    }
    final oriented = ScanFilters.orientAndResize(
      decoded,
      maxDimension: options.maxDimension,
    );
    final out = _finishPipeline(oriented, options);
    final bytes = Uint8List.fromList(
      img.encodeJpg(out, quality: options.jpegQuality.clamp(50, 98)),
    );
    return ScanPageResult(
      bytes: bytes,
      width: out.width,
      height: out.height,
      previewBytes: _encodePreview(out),
    );
  }

  /// Detects a document quadrilateral on the original capture (for prefilling
  /// the manual perspective dialog). Returns null when the scene is ambiguous
  /// or the background is a plain scanner surface.
  Future<ScanQuad?> detectPerspective(Uint8List source) async {
    try {
      return await Isolate.run(() {
        final decoded = img.decodeImage(source);
        if (decoded == null) return null;
        final oriented = ScanFilters.orientAndResize(
          decoded,
          maxDimension: 1200,
        );
        return ScanFilters.detectDocumentQuad(oriented) ??
            ScanFilters.detectDocumentQuadByEdges(oriented);
      });
    } catch (_) {
      return null;
    }
  }

  static img.Image _finishPipeline(
    img.Image oriented,
    ScanPageOptions options,
  ) {
    var image = oriented;
    final turns = options.normalizedQuarterTurns;
    if (turns != 0) image = ScanFilters.rotate90(image, turns);
    final quad = options.perspective;
    if (quad != null && !quad.isFull) {
      image = ScanFilters.rectifyPerspective(
        image,
        quad,
        maxDimension: options.maxDimension,
      );
    }
    if (options.autoStraighten) image = ScanFilters.deskew(image);
    if (options.autoCrop) image = ScanFilters.autoCrop(image);
    var out = ScanFilters.apply(image, options.filter);
    if (options.crop != null) {
      out = ScanFilters.cropNormalized(out, options.crop);
    }
    return out;
  }

  static Uint8List _encodePreview(img.Image out) {
    final longest = math.max(out.width, out.height);
    var small = out;
    if (longest > previewMaxDimension) {
      final ratio = previewMaxDimension / longest;
      small = img.copyResize(
        out,
        width: math.max(1, (out.width * ratio).round()),
        height: math.max(1, (out.height * ratio).round()),
        interpolation: img.Interpolation.average,
      );
    }
    return Uint8List.fromList(img.encodeJpg(small, quality: 72));
  }

  /// Filters one captured page. [filter] overrides [blackWhite] when provided.
  Future<ScanPageResult> processPage(
    Uint8List source, {
    bool blackWhite = true,
    ScanFilterMode? filter,
    bool autoCrop = true,
    bool autoStraighten = true,
    int maxDimension = maxCapturedDimension,
    int jpegQuality = 90,
    int quarterTurns = 0,
    ScanCrop? crop,
  }) {
    final options = ScanPageOptions(
      filter: filter ?? (blackWhite ? ScanFilterMode.bw : ScanFilterMode.color),
      autoCrop: autoCrop,
      autoStraighten: autoStraighten,
      maxDimension: maxDimension,
      jpegQuality: jpegQuality,
      quarterTurns: quarterTurns,
      crop: crop,
    );
    return renderPage(source, options: options);
  }

  /// Pure adaptive-threshold "Ч/Б документ" filter used by the scanner and
  /// tests (black-on-white document look, resistant to uneven lighting).
  static img.Image applyScanFilter(img.Image source) =>
      ScanFilters.applyBw(source);

  /// Colour/photo document enhancement preset.
  static img.Image enhanceColor(img.Image source) =>
      ScanFilters.applyColor(source);

  /// Rotates a page by [quarterTurns] × 90° (positive = clockwise).
  Future<ScanPageResult> rotatePage(Uint8List source, {int quarterTurns = 1}) {
    final turns = quarterTurns == 0 ? 1 : quarterTurns;
    return Isolate.run(() {
      final decoded = img.decodeImage(source);
      if (decoded == null) {
        throw const FormatException('Не удалось декодировать изображение.');
      }
      final rotated = ScanFilters.rotate90(decoded, turns);
      final bytes = Uint8List.fromList(img.encodeJpg(rotated, quality: 90));
      return ScanPageResult(
        bytes: bytes,
        width: rotated.width,
        height: rotated.height,
        previewBytes: _encodePreview(rotated),
      );
    });
  }

  /// Crops an image by a normalized [crop] rectangle.
  Future<ScanPageResult> cropPage(
    Uint8List source,
    ScanCrop crop, {
    int jpegQuality = 90,
  }) {
    return Isolate.run(() {
      final decoded = img.decodeImage(source);
      if (decoded == null) {
        throw const FormatException('Не удалось декодировать изображение.');
      }
      final out = ScanFilters.cropNormalized(decoded, crop);
      final bytes = Uint8List.fromList(
        img.encodeJpg(out, quality: jpegQuality.clamp(50, 98)),
      );
      return ScanPageResult(
        bytes: bytes,
        width: out.width,
        height: out.height,
        previewBytes: _encodePreview(out),
      );
    });
  }

  /// Splits a double-page spread into two separate rendered scan pages.
  Future<(ScanPageResult left, ScanPageResult right)> splitSpreadPage(
    Uint8List source, {
    ScanPageOptions options = const ScanPageOptions(),
    double splitRatio = 0.5,
  }) {
    return Isolate.run(() {
      final decoded = img.decodeImage(source);
      if (decoded == null) {
        throw const FormatException('Не удалось декодировать изображение.');
      }
      final oriented = ScanFilters.orientAndResize(
        decoded,
        maxDimension: options.maxDimension,
      );
      final (rawLeft, rawRight) = ScanFilters.splitDoublePage(
        oriented,
        splitRatio: splitRatio,
      );
      ScanPageResult pack(img.Image page) {
        final b = Uint8List.fromList(img.encodeJpg(page, quality: 92));
        return ScanPageResult(
          bytes: b,
          width: page.width,
          height: page.height,
          previewBytes: _encodePreview(page),
        );
      }

      return (pack(rawLeft), pack(rawRight));
    });
  }

  /// Derives a readable filename/title from the first OCR line of page 1.
  static String suggestScanTitle(String ocrText, {DateTime? now}) {
    final dt = now ?? DateTime.now();
    final fallback =
        'Скан_${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    for (final raw in ocrText.split('\n')) {
      final clean = raw
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
          .trim();
      if (clean.length < 6) continue;
      final letters = RegExp(r'[А-Яа-яЁёA-Za-z]').allMatches(clean).length;
      if (letters < 4) continue;
      return clean.length > 72 ? clean.substring(0, 72).trim() : clean;
    }
    return fallback;
  }

  /// Builds a single A4 PDF from filtered JPEG/PNG pages. When [ocrPageTexts]
  /// and [ttfFontBytes] are provided, embeds an invisible searchable Cyrillic
  /// text layer behind each page image. Runs in an isolate.
  Future<Uint8List> buildPdf(
    List<Uint8List> pageBytes, {
    String title = 'Скан документа',
    List<String>? ocrPageTexts,
    Uint8List? ttfFontBytes,
    ScanPdfPreset? preset,
  }) {
    if (pageBytes.isEmpty) throw ArgumentError('Нет страниц для PDF.');
    final copy = [for (final b in pageBytes) Uint8List.fromList(b)];
    final texts = ocrPageTexts == null ? null : List<String>.from(ocrPageTexts);
    final fontCopy = ttfFontBytes == null ? null : Uint8List.fromList(ttfFontBytes);
    return Isolate.run(
      () => _buildPdfSync(copy, title, texts, fontCopy, preset),
    );
  }

  static Future<Uint8List> _buildPdfSync(
    List<Uint8List> pages,
    String title,
    List<String>? ocrPageTexts,
    Uint8List? ttfFontBytes,
    ScanPdfPreset? preset,
  ) async {
    final pdf = pw.Document(
      author: 'DocRadar',
      creator: 'DocRadar',
      title: title,
      compress: true,
    );
    pw.Font? font;
    if (ttfFontBytes != null && ttfFontBytes.isNotEmpty) {
      try {
        font = pw.Font.ttf(ByteData.sublistView(ttfFontBytes));
      } catch (_) {
        font = null;
      }
    }
    for (var i = 0; i < pages.length; i++) {
      var bytes = pages[i];
      var decoded = img.decodeImage(bytes);
      if (decoded == null) {
        throw const FormatException('Некорректное изображение страницы.');
      }
      if (preset != null) {
        final longest = math.max(decoded.width, decoded.height);
        if (longest > preset.maxDimension) {
          final ratio = preset.maxDimension / longest;
          decoded = img.copyResize(
            decoded,
            width: math.max(1, (decoded.width * ratio).round()),
            height: math.max(1, (decoded.height * ratio).round()),
            interpolation: img.Interpolation.average,
          );
        }
        bytes = Uint8List.fromList(
          img.encodeJpg(decoded, quality: preset.jpegQuality),
        );
      }
      final landscape = decoded.width > decoded.height;
      final pageText =
          ocrPageTexts != null && i < ocrPageTexts.length
          ? ocrPageTexts[i].trim()
          : '';
      pdf.addPage(
        pw.Page(
          pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(12),
          build: (context) {
            final imageWidget = pw.Center(
              child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
            );
            if (pageText.isEmpty || font == null) return imageWidget;
            return pw.Stack(
              fit: pw.StackFit.expand,
              children: [
                pw.Positioned.fill(
                  child: pw.Opacity(
                    opacity: 0.002,
                    child: pw.Text(
                      pageText.length > 12000
                          ? pageText.substring(0, 12000)
                          : pageText,
                      style: pw.TextStyle(font: font, fontSize: 6),
                    ),
                  ),
                ),
                imageWidget,
              ],
            );
          },
        ),
      );
    }
    return Uint8List.fromList(await pdf.save());
  }
}
