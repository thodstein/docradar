import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../core/ocr/ocr_options.dart';
import '../core/ocr/ocr_quality.dart';
import '../core/ocr/scan_filters.dart';
import '../core/utils/safe_log.dart';
import 'pdf_render_service.dart';
import 'winrt_ocr_bridge.dart';

enum OcrStatus { done, lowQuality, empty, engineUnavailable, failed, cancelled }

class OcrOutcome {
  const OcrOutcome({
    required this.text,
    required this.status,
    required this.qualityScore,
    this.qualityReason,
    this.engineMessage,
    this.pageCount = 1,
    this.usedTextLayer = false,
    this.pagesProcessed = 0,
    this.meanConfidence,
    this.pagesSkipped = 0,
    this.retried = false,
    this.preservedExistingText = false,
  });

  final String text;
  final OcrStatus status;
  final int qualityScore;
  final String? qualityReason;
  final String? engineMessage;
  final int pageCount;
  final bool usedTextLayer;
  final int pagesProcessed;

  /// Mean Tesseract word confidence (0..100), when the engine reports it.
  final double? meanConfidence;

  /// Scanned PDF pages above the configured raster limit that were skipped.
  final int pagesSkipped;

  /// Whether the automatic low-quality retry pass was attempted.
  final bool retried;

  /// True when a rerun produced no text and the previously saved OCR text was
  /// kept untouched (no data loss).
  final bool preservedExistingText;

  String get dbStatus => switch (status) {
    OcrStatus.done => 'done',
    OcrStatus.lowQuality => 'low_quality',
    OcrStatus.empty => 'empty',
    OcrStatus.engineUnavailable => 'unavailable',
    OcrStatus.failed => 'failed',
    OcrStatus.cancelled => 'cancelled',
  };
}

class OcrProgress {
  const OcrProgress(this.fraction, this.stage);
  final double fraction;
  final String stage;
}

class _EngineResult {
  const _EngineResult({
    required this.text,
    required this.engine,
    this.confidence,
  });
  final String text;
  final String engine;
  final double? confidence;
}

class _PreparedImage {
  const _PreparedImage({
    required this.bytes,
    required this.width,
    required this.height,
  });
  final Uint8List bytes;
  final int width;
  final int height;
}

class _AttemptResult {
  const _AttemptResult({
    required this.text,
    required this.quality,
    required this.width,
    required this.height,
    required this.engineFailed,
    this.confidence,
    this.engine,
  });

  final String text;
  final OcrQualityResult quality;
  final int width;
  final int height;
  final bool engineFailed;
  final double? confidence;
  final String? engine;
}

class _ImageRecognition {
  const _ImageRecognition({
    required this.text,
    required this.quality,
    required this.width,
    required this.height,
    required this.engineFailed,
    this.confidence,
    this.retried = false,
  });

  final String text;
  final OcrQualityResult quality;
  final int width;
  final int height;
  final bool engineFailed;
  final double? confidence;
  final bool retried;
}

class _OcrCancelled implements Exception {
  const _OcrCancelled();
}

/// Offline OCR pipeline.
///
/// * PDF files with an embedded text layer are extracted directly with pdfrx
///   (no OCR needed, highest fidelity). Scanned pages are rasterized and sent
///   to the offline engine; pages above the configured limit are reported.
/// * Images are preprocessed in a background isolate (EXIF orientation,
///   resize/upscale, optional deskew/auto-crop, contrast or adaptive B/W),
///   recognized by Tesseract or Windows.Media.Ocr, and optionally retried
///   with an alternate preprocessing/PSM when the first pass is weak.
/// * Windows: built-in offline `Windows.Media.Ocr` (WinRT) with fallback to a
///   local `tesseract` executable using bundled `rus`/`eng` traineddata.
/// * Android/iOS: bundled `flutter_tesseract_ocr` with rus+eng traineddata.
/// * Linux: a local `tesseract` executable (PATH or DOCRADAR_TESSERACT).
/// * Temporary raster files live only in the caller's isolated temp directory
///   (`vault/tmp`) and are deleted in `finally`.
class OcrService {
  OcrService({
    required this.tempDirProvider,
    this.tessDataDirProvider,
    WindowsOcrBridge? winOcrBridge,
    OcrOptions defaultOptions = const OcrOptions(),
  }) : _winOcr = winOcrBridge,
       _defaultOptions = defaultOptions;

  final Future<Directory> Function() tempDirProvider;
  final Future<Directory> Function()? tessDataDirProvider;
  final OcrOptions _defaultOptions;
  WindowsOcrBridge? _winOcr;

  static const _minCharsPerPage = 40;
  static const _maxImageDimension = 3600;
  static const _winMaxImageDimension = 2400;

  static int _tempCounter = 0;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  WindowsOcrBridge? get _windowsBridge =>
      !kIsWeb && Platform.isWindows ? (_winOcr ??= WindowsOcrBridge()) : null;

  /// Whether an image-based OCR engine is reachable on this platform.
  Future<bool> get imageEngineAvailable async {
    if (_isMobile) return true;
    if (!kIsWeb &&
        Platform.isWindows &&
        (_windowsBridge?.isSupported ?? false)) {
      return true;
    }
    return await _findTesseractExecutable() != null;
  }

  /// Human-readable description of the active recognition backend (used by
  /// the Help screen and diagnostics).
  Future<String> describeEngine() async {
    if (_isMobile)
      return 'Android/iOS: Tesseract 5 (rus+eng, офлайн, встроенный)';
    final tesseract = await _findTesseractExecutable();
    if (Platform.isWindows) {
      return tesseract == null
          ? 'Windows: Windows.Media.Ocr (rus+eng, встроенный офлайн)'
          : 'Windows: Windows.Media.Ocr + Tesseract ($tesseract)';
    }
    return tesseract == null
        ? 'OCR сканов недоступен: установите Tesseract'
        : 'Linux: Tesseract ($tesseract)';
  }

  Future<String?> _findTesseractExecutable() async {
    final fromEnv = Platform.environment['DOCRADAR_TESSERACT'];
    if (fromEnv != null &&
        fromEnv.trim().isNotEmpty &&
        File(fromEnv.trim()).existsSync()) {
      return fromEnv.trim();
    }
    try {
      final result = await Process.run(Platform.isWindows ? 'where' : 'which', [
        'tesseract',
      ], runInShell: true);
      if (result.exitCode == 0) {
        final stdoutText = result.stdout.toString();
        final first = stdoutText
            .split(RegExp(r'\r?\n'))
            .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
        if (first.trim().isNotEmpty && File(first.trim()).existsSync()) {
          return first.trim();
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Directory> _ensureTempDir() async {
    final dir = await tempDirProvider();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<Directory> _ensureTessData() async {
    final base = await (tessDataDirProvider?.call() ?? tempDirProvider());
    final dir = Directory(p.join(base.path, 'tessdata'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    for (final name in const ['rus.traineddata', 'eng.traineddata']) {
      final f = File(p.join(dir.path, name));
      if (!f.existsSync() || f.lengthSync() < 1024) {
        final data = await rootBundle.load('assets/tessdata/$name');
        await f.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
    }
    return dir;
  }

  /// Normalizes engine output: CRLF/CR/form-feed to LF, strips BOM and control
  /// characters, trims trailing spaces and collapses excess blank lines.
  static final RegExp _hyphenBreak = RegExp(
    r'([А-Яа-яЁёA-Za-z])[ \t]*[-‐‑\u00AD][ \t]*\n[ \t]*([а-яёa-z])',
  );
  static final RegExp _spaceBeforePunct = RegExp(r'[ \t]+([,.;:!?])');

  static String normalizeOcrText(String raw) {
    var text = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\f', '\n')
        .replaceAll('\u00AD', '');
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    text = text.replaceAll(
      RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]'),
      '',
    );
    // Re-join words hyphenated across line breaks (common in scanned books and
    // letters): «доку-\nменты» → «документы». Digits/uppercase not touched.
    for (var i = 0; i < 3; i++) {
      text = text.replaceAllMapped(_hyphenBreak, (m) => '${m[1]}${m[2]}');
    }
    // OCR inserts spaces before punctuation; remove them without touching
    // decimal separators or ordinary word spacing.
    text = text.replaceAllMapped(_spaceBeforePunct, (m) => m[1]!);
    final lines = text
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+$'), ''));
    return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// Parses Tesseract TSV output (single image/page) into normalized text and
  /// length-weighted mean word confidence (0..100).
  static ({String text, double? meanConfidence}) parseTesseractTsv(String raw) {
    final out = <String>[];
    var currentKey = '';
    var currentBlock = '';
    final words = <String>[];
    var confWeighted = 0.0;
    var confWeight = 0;
    void flush() {
      if (words.isEmpty) return;
      final line = words.join(' ').trim();
      if (line.isNotEmpty) out.add(line);
      words.clear();
    }

    for (final rawLine in raw.replaceAll('\r\n', '\n').split('\n')) {
      if (rawLine.trim().isEmpty) continue;
      final cols = rawLine.split('\t');
      if (cols.length < 12) continue;
      final level = int.tryParse(cols[0]);
      if (level != 5) continue;
      final word = cols[11].trim();
      if (word.isEmpty) continue;
      final key = '${cols[1]}:${cols[2]}:${cols[3]}:${cols[4]}';
      final block = '${cols[1]}:${cols[2]}:${cols[3]}';
      if (currentKey.isNotEmpty && key != currentKey) {
        flush();
        if (block != currentBlock && out.isNotEmpty) out.add('');
      }
      currentKey = key;
      currentBlock = block;
      words.add(word);
      final conf = double.tryParse(cols[10]);
      if (conf != null && conf >= 0) {
        final weight = word.runes.length.clamp(1, 40);
        confWeighted += conf * weight;
        confWeight += weight;
      }
    }
    flush();
    final text = normalizeOcrText(out.join('\n'));
    final confidence = confWeight > 0
        ? (confWeighted / confWeight).clamp(0.0, 100.0)
        : null;
    return (text: text, meanConfidence: confidence);
  }

  /// CLI arguments for desktop Tesseract (TSV output carries word confidence).
  static List<String> tesseractCliArgs(
    String imagePath,
    String tessDataDir,
    OcrOptions options,
  ) => [
    imagePath,
    'stdout',
    '-l',
    options.normalizedLanguages,
    '--tessdata-dir',
    tessDataDir,
    '--psm',
    '${options.normalizedPsm}',
    '-c',
    'preserve_interword_spaces=1',
    'tsv',
  ];

  /// Arguments forwarded to the `flutter_tesseract_ocr` plugin.
  static Map<String, String> mobileTesseractArgs(
    OcrOptions options, {
    int? psmOverride,
  }) => {
    'preserve_interword_spaces': '1',
    'psm': '${psmOverride ?? options.normalizedPsm}',
  };

  /// Recognizes text from [file] (PDF, image or plain text). Never throws for
  /// engine problems: they are returned as `engineUnavailable` / `failed`.
  Future<OcrOutcome> recognizeFile(
    File file, {
    required String filename,
    required String mimeType,
    OcrOptions? options,
    void Function(OcrProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final opts = options ?? _defaultOptions;
    try {
      if (PdfRenderService.isPdfMime(mimeType, filename)) {
        return await _recognizePdf(
          file,
          filename: filename,
          options: opts,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
      }
      if (_isPlainText(mimeType, filename)) {
        onProgress?.call(const OcrProgress(0.1, 'Чтение текста'));
        return await _recognizePlainText(
          file,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
      }
      if (PdfRenderService.isImageMime(mimeType, filename)) {
        onProgress?.call(const OcrProgress(0.05, 'Подготовка изображения'));
        return await _recognizeImageFile(
          file,
          options: opts,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
      }
      return const OcrOutcome(
        text: '',
        status: OcrStatus.engineUnavailable,
        qualityScore: 0,
        engineMessage: 'Распознавание поддерживается для PDF, изображений и текстовых файлов (TXT/MD/CSV).',
      );
    } catch (e) {
      if (e is _OcrCancelled) {
        return const OcrOutcome(
          text: '',
          status: OcrStatus.cancelled,
          qualityScore: 0,
          engineMessage: 'Распознавание отменено.',
        );
      }
      SafeLog.warn('OCR pipeline error: ${e.runtimeType}', name: 'ocr');
      return OcrOutcome(
        text: '',
        status: OcrStatus.failed,
        qualityScore: 0,
        engineMessage:
            'Ошибка распознавания: ${e is FormatException ? e.message : e.runtimeType}',
      );
    }
  }

  bool _isPlainText(String mimeType, String filename) {
    final lower = filename.toLowerCase();
    return (mimeType.startsWith('text/') && mimeType != 'text/html') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.md') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.log');
  }

  Future<OcrOutcome> _recognizePlainText(
    File file, {
    void Function(OcrProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) throw const _OcrCancelled();
    final bytes = await file.readAsBytes();
    String text;
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      final units = <int>[];
      for (var i = 2; i + 1 < bytes.length; i += 2) {
        units.add(bytes[i] | (bytes[i + 1] << 8));
      }
      text = String.fromCharCodes(units);
    } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      final units = <int>[];
      for (var i = 2; i + 1 < bytes.length; i += 2) {
        units.add((bytes[i] << 8) | bytes[i + 1]);
      }
      text = String.fromCharCodes(units);
    } else {
      text = utf8.decode(bytes, allowMalformed: true);
    }
    final normalized = normalizeOcrText(text);
    final quality = const OcrQualityEvaluator().evaluate(
      text: normalized,
      textLayer: true,
    );
    onProgress?.call(const OcrProgress(1.0, 'Готово'));
    return OcrOutcome(
      text: normalized,
      status: normalized.isEmpty
          ? OcrStatus.empty
          : (quality.isLow ? OcrStatus.lowQuality : OcrStatus.done),
      qualityScore: normalized.isEmpty ? 0 : quality.score,
      qualityReason: quality.reason,
      pageCount: 1,
      usedTextLayer: true,
      pagesProcessed: 1,
    );
  }

  Future<OcrOutcome> _recognizePdf(
    File file, {
    required String filename,
    required OcrOptions options,
    void Function(OcrProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(const OcrProgress(0.05, 'Открытие PDF'));
    final bytes = await file.readAsBytes();
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openData(bytes);
    } catch (_) {
      return const OcrOutcome(
        text: '',
        status: OcrStatus.failed,
        qualityScore: 0,
        engineMessage: 'PDF защищён паролем или повреждён — текст не извлечён.',
      );
    }
    try {
      final total = doc.pages.length;
      if (total == 0) {
        return const OcrOutcome(
          text: '',
          status: OcrStatus.empty,
          qualityScore: 0,
          qualityReason: 'В PDF нет страниц.',
          engineMessage: 'PDF не содержит страниц.',
          pageCount: 0,
        );
      }
      final pageTexts = <String>[];
      final pagesWithoutText = <int>[];
      for (var i = 0; i < total; i++) {
        if (isCancelled?.call() ?? false) throw const _OcrCancelled();
        String raw = '';
        try {
          final loaded = await doc.pages[i].loadText();
          raw = loaded?.fullText ?? '';
        } catch (_) {
          raw = '';
        }
        final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
        pageTexts.add(raw);
        final letterCount = _letterCount(collapsed);
        if (letterCount < _minCharsPerPage) pagesWithoutText.add(i);
        onProgress?.call(
          OcrProgress(
            0.1 + 0.3 * (i + 1) / total,
            'Чтение текстового слоя · стр. ${i + 1} из $total',
          ),
        );
      }

      // Pure text-layer PDF: no OCR engine needed.
      if (pagesWithoutText.isEmpty) {
        final fullText = normalizeOcrText(pageTexts.join('\n\n'));
        final quality = const OcrQualityEvaluator().evaluate(
          text: fullText,
          textLayer: true,
        );
        onProgress?.call(const OcrProgress(1.0, 'Готово'));
        return OcrOutcome(
          text: fullText,
          status: fullText.isEmpty
              ? OcrStatus.empty
              : (quality.isLow ? OcrStatus.lowQuality : OcrStatus.done),
          qualityScore: fullText.isEmpty ? 0 : quality.score,
          qualityReason: quality.reason,
          pageCount: total,
          usedTextLayer: true,
          pagesProcessed: total,
        );
      }

      final textPages = total - pagesWithoutText.length;
      final partialLayerText = normalizeOcrText(pageTexts.join('\n\n'));

      if (!await imageEngineAvailable) {
        final quality = const OcrQualityEvaluator().evaluate(
          text: partialLayerText,
          textLayer: true,
        );
        onProgress?.call(const OcrProgress(1.0, 'Движок OCR недоступен'));
        return OcrOutcome(
          text: partialLayerText,
          status: partialLayerText.isEmpty
              ? OcrStatus.engineUnavailable
              : OcrStatus.lowQuality,
          qualityScore: partialLayerText.isEmpty ? 0 : quality.score,
          qualityReason: partialLayerText.isEmpty ? null : 'Сканы без текстового слоя не распознаны: движок OCR недоступен на этом устройстве.',
          engineMessage: _unavailableMessage,
          pageCount: total,
          usedTextLayer: textPages > 0,
          pagesProcessed: textPages,
          pagesSkipped: pagesWithoutText.length,
        );
      }

      final maxPages = options.normalizedMaxRasterPages;
      final targets = pagesWithoutText.take(maxPages).toList();
      final skipped = pagesWithoutText.length - targets.length;
      var ocrPagesUsed = 0;
      var processedPages = textPages;
      var confWeighted = 0.0;
      var confWeight = 0;
      double? meanConfidence;
      int? firstWidth;
      int? firstHeight;
      var lastError = false;

      // On Windows with WinRT and >= 2 scanned pages, batch up to 8 pages into
      // a single PowerShell/WinRT invocation for a 5–10× speedup.
      final useWinBatch =
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.windows &&
          targets.length >= 2 &&
          (_winOcr ?? WindowsOcrBridge()).isSupported;
      if (useWinBatch) {
        final bridge = _winOcr ??= WindowsOcrBridge();
        final langTag = WindowsOcrBridge.languageTagFor(
          options.normalizedLanguages,
        );
        final tempDir = await _ensureTempDir();
        const chunkSize = 8;
        for (var start = 0; start < targets.length; start += chunkSize) {
          if (isCancelled?.call() ?? false) throw const _OcrCancelled();
          final end = start + chunkSize < targets.length
              ? start + chunkSize
              : targets.length;
          final chunkFiles = <File>[];
          final chunkIndices = <int>[];
          try {
            for (var k = start; k < end; k++) {
              final index = targets[k];
              final page = doc.pages[index];
              processedPages++;
              final scale = _uniformPdfScale(
                page.width,
                page.height,
                options.normalizedRasterDpi,
              );
              final rendered = await page.render(
                fullWidth: page.width * scale,
                fullHeight: page.height * scale,
              );
              if (rendered == null) {
                lastError = true;
                continue;
              }
              try {
                final raster = PdfRenderService.encodeRendered(
                  rendered,
                  jpegQuality: options.normalizedJpegQuality,
                );
                firstWidth ??= rendered.width;
                firstHeight ??= rendered.height;
                final f = File(
                  p.join(
                    tempDir.path,
                    'ocr_winbatch_${++_tempCounter}_$index.jpg',
                  ),
                );
                await f.writeAsBytes(raster.imageBytes, flush: true);
                chunkFiles.add(f);
                chunkIndices.add(index);
              } finally {
                rendered.dispose();
              }
            }
            if (chunkFiles.isEmpty) continue;
            onProgress?.call(
              OcrProgress(
                0.4 + 0.55 * start / targets.length,
                'Пакетное распознавание WinRT · ${start + 1}–$end из ${targets.length}',
              ),
            );
            final batchTexts = await bridge.recognizeBatch(
              chunkFiles,
              language: langTag,
            );
            if (batchTexts != null) {
              for (var j = 0; j < chunkIndices.length; j++) {
                final idx = chunkIndices[j];
                final txt = j < batchTexts.length ? batchTexts[j] : null;
                if (txt == null) {
                  lastError = true;
                  continue;
                }
                final ocrText = normalizeOcrText(txt);
                if (ocrText.isNotEmpty) {
                  final layerLetters = _letterCount(pageTexts[idx].trim());
                  if (layerLetters < _minCharsPerPage ||
                      _letterCount(ocrText) >= layerLetters) {
                    pageTexts[idx] = ocrText;
                    ocrPagesUsed++;
                  }
                }
              }
            } else {
              for (var j = 0; j < chunkIndices.length; j++) {
                if (isCancelled?.call() ?? false) throw const _OcrCancelled();
                final idx = chunkIndices[j];
                final rawBytes = await chunkFiles[j].readAsBytes();
                final recognized = await _recognizeBytes(
                  rawBytes,
                  options: options,
                  isCancelled: isCancelled,
                  onProgress: (_, _) {},
                );
                if (recognized.engineFailed) {
                  lastError = true;
                } else {
                  final ocrText = normalizeOcrText(recognized.text);
                  if (ocrText.isNotEmpty) {
                    final layerLetters = _letterCount(pageTexts[idx].trim());
                    if (layerLetters < _minCharsPerPage ||
                        _letterCount(ocrText) >= layerLetters) {
                      pageTexts[idx] = ocrText;
                      ocrPagesUsed++;
                    }
                  }
                }
              }
            }
          } catch (e) {
            if (e is _OcrCancelled) rethrow;
            lastError = true;
          } finally {
            for (final f in chunkFiles) {
              try {
                if (f.existsSync()) f.deleteSync();
              } catch (_) {}
            }
          }
          onProgress?.call(
            OcrProgress(
              0.4 + 0.55 * end / targets.length,
              'Распознавание сканов · $end из ${targets.length}',
            ),
          );
        }
      } else {
      for (var k = 0; k < targets.length; k++) {
        if (isCancelled?.call() ?? false) throw const _OcrCancelled();
        final index = targets[k];
        final page = doc.pages[index];
        processedPages++;
        PdfImage? rendered;
        try {
          final scale = _uniformPdfScale(
            page.width,
            page.height,
            options.normalizedRasterDpi,
          );
          rendered = await page.render(
            fullWidth: page.width * scale,
            fullHeight: page.height * scale,
          );
          if (rendered == null) {
            lastError = true;
            continue;
          }
          final raster = PdfRenderService.encodeRendered(
            rendered,
            jpegQuality: options.normalizedJpegQuality,
          );
          final recognized = await _recognizeBytes(
            raster.imageBytes,
            options: options,
            isCancelled: isCancelled,
            onProgress: (fraction, stage) {
              onProgress?.call(
                OcrProgress(
                  0.4 + 0.55 * (k + fraction) / targets.length,
                  'Страница ${k + 1} из ${targets.length}: $stage',
                ),
              );
            },
          );
          final ocrText = normalizeOcrText(recognized.text);
          if (recognized.engineFailed) {
            lastError = true;
          } else if (ocrText.isNotEmpty) {
            final layerText = pageTexts[index].trim();
            final layerLetters = _letterCount(layerText);
            // Pages with an insufficient text layer always prefer real OCR
            // text; otherwise only replace a richer embedded layer.
            if (layerLetters < _minCharsPerPage ||
                _letterCount(ocrText) >= layerLetters) {
              pageTexts[index] = ocrText;
              ocrPagesUsed++;
              final letters = _letterCount(ocrText);
              if (recognized.confidence != null && letters > 0) {
                confWeighted += recognized.confidence! * letters;
                confWeight += letters;
              }
            }
          }
          final w = rendered.width;
          final h = rendered.height;
          firstWidth ??= w;
          firstHeight ??= h;
        } catch (e) {
          if (e is _OcrCancelled) rethrow;
          lastError = true;
          SafeLog.warn('PDF page OCR failed: ${e.runtimeType}', name: 'ocr');
        } finally {
          rendered?.dispose();
        }
        onProgress?.call(
          OcrProgress(
            0.4 + 0.55 * (k + 1) / targets.length,
            'Распознавание сканов · ${k + 1} из ${targets.length}',
          ),
        );
      }
      }

      if (confWeight > 0) meanConfidence = confWeighted / confWeight;
      final fullText = normalizeOcrText(pageTexts.join('\n\n'));
      final usedTextLayer = textPages > 0 && ocrPagesUsed == 0;
      final quality = const OcrQualityEvaluator().evaluate(
        text: fullText,
        meanConfidence: meanConfidence,
        imageWidth: firstWidth,
        imageHeight: firstHeight,
        textLayer: ocrPagesUsed == 0,
      );
      final status = fullText.isEmpty
          ? (lastError ? OcrStatus.failed : OcrStatus.empty)
          : (quality.isLow ? OcrStatus.lowQuality : OcrStatus.done);
      final noteParts = <String>[];
      if (skipped > 0) {
        noteParts.add(
          'Распознаны первые ${targets.length} из ${pagesWithoutText.length} сканированных страниц (лимит настроек: $maxPages).',
        );
      }
      if (lastError) {
        noteParts.add(
          targets.length > 1
              ? 'Часть страниц не удалось обработать.'
              : 'Скан-страницу не удалось обработать.',
        );
      }
      final msg = status == OcrStatus.failed
          ? 'Не удалось распознать сканированные страницы PDF.'
          : (noteParts.isEmpty ? null : noteParts.join(' '));
      final reason = quality.reason;
      final mergedReason = reason == null
          ? null
          : (noteParts.isEmpty ? reason : '$reason ${noteParts.join(' ')}');
      onProgress?.call(const OcrProgress(1.0, 'Готово'));
      return OcrOutcome(
        text: fullText,
        status: status,
        qualityScore: fullText.isEmpty ? 0 : quality.score,
        qualityReason: mergedReason,
        engineMessage: msg,
        pageCount: total,
        usedTextLayer: usedTextLayer,
        pagesProcessed: processedPages,
        meanConfidence: meanConfidence,
        pagesSkipped: skipped,
      );
    } finally {
      await doc.dispose();
    }
  }

  static double _uniformPdfScale(
    double pageWidth,
    double pageHeight,
    double dpi,
  ) {
    if (pageWidth <= 0 || pageHeight <= 0) return 1;
    var scale = dpi / 72.0;
    var w = pageWidth * scale;
    var h = pageHeight * scale;
    final minScale = 200.0 / (pageWidth < pageHeight ? pageWidth : pageHeight);
    if (w < 200 || h < 200) {
      scale = scale < minScale ? minScale : scale;
      w = pageWidth * scale;
      h = pageHeight * scale;
    }
    final maxScale = (4200.0 / pageWidth) < (5800.0 / pageHeight)
        ? 4200.0 / pageWidth
        : 5800.0 / pageHeight;
    if (scale > maxScale) scale = maxScale;
    return scale;
  }

  static int _letterCount(String text) =>
      RegExp(r'[А-Яа-яЁёA-Za-z0-9]').allMatches(text).length;

  Future<OcrOutcome> _recognizeImageFile(
    File file, {
    required OcrOptions options,
    void Function(OcrProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (!await imageEngineAvailable) {
      return const OcrOutcome(
        text: '',
        status: OcrStatus.engineUnavailable,
        qualityScore: 0,
        engineMessage: _unavailableMessageText,
        pageCount: 1,
      );
    }
    try {
      if (isCancelled?.call() ?? false) throw const _OcrCancelled();
      final bytes = await file.readAsBytes();
      final recognized = await _recognizeBytes(
        bytes,
        options: options,
        isCancelled: isCancelled,
        onProgress: (fraction, stage) =>
            onProgress?.call(OcrProgress(0.05 + 0.95 * fraction, stage)),
      );
      if (recognized.engineFailed) {
        return const OcrOutcome(
          text: '',
          status: OcrStatus.engineUnavailable,
          qualityScore: 0,
          engineMessage: _unavailableMessageText,
          pageCount: 1,
          pagesProcessed: 1,
        );
      }
      final text = normalizeOcrText(recognized.text);
      if (text.isEmpty) {
        return const OcrOutcome(
          text: '',
          status: OcrStatus.empty,
          qualityScore: 0,
          qualityReason: OcrQualityEvaluator.lowQualityMessage,
          pageCount: 1,
          pagesProcessed: 1,
        );
      }
      final quality = recognized.quality;
      onProgress?.call(const OcrProgress(1.0, 'Готово'));
      return OcrOutcome(
        text: text,
        status: quality.isLow ? OcrStatus.lowQuality : OcrStatus.done,
        qualityScore: quality.score,
        qualityReason: quality.reason,
        pageCount: 1,
        pagesProcessed: 1,
        meanConfidence: recognized.confidence,
        retried: recognized.retried,
      );
    } on FormatException catch (e) {
      return OcrOutcome(
        text: '',
        status: OcrStatus.failed,
        qualityScore: 0,
        engineMessage: e.message.isNotEmpty
            ? 'Не удалось декодировать изображение: ${e.message}'
            : 'Не удалось декодировать изображение.',
        pageCount: 1,
      );
    }
  }

  static const String _unavailableMessageText =
      'Движок OCR недоступен на этом устройстве. На Windows используется встроенный Windows.Media.Ocr; '
      'на Linux установите Tesseract в PATH (или укажите DOCRADAR_TESSERACT). Текстовые PDF распознаются всегда.';

  String get _unavailableMessage => _unavailableMessageText;

  Future<_PreparedImage> _prepareImage(
    Uint8List raw,
    OcrOptions options,
    OcrPreprocessMode mode,
  ) {
    final deskew = options.deskew;
    final autoCrop = options.autoCrop;
    final quality = options.normalizedJpegQuality;
    return Isolate.run(() {
      final decoded = img.decodeImage(raw);
      if (decoded == null) {
        throw const FormatException('формат не поддерживается');
      }
      final off = mode == OcrPreprocessMode.off;
      final adaptive = mode == OcrPreprocessMode.document;
      final prepared = ScanFilters.prepareForOcr(
        decoded,
        maxDimension: _maxImageDimension,
        deskew: !off && deskew,
        autoCrop: !off && autoCrop,
        grayscale: !off,
        adaptiveThreshold: adaptive,
        upscale: !off,
      );
      final jpg = img.encodeJpg(prepared, quality: quality);
      return _PreparedImage(
        bytes: Uint8List.fromList(jpg),
        width: prepared.width,
        height: prepared.height,
      );
    });
  }

  Future<_ImageRecognition> _recognizeBytes(
    Uint8List raw, {
    required OcrOptions options,
    required bool Function()? isCancelled,
    required void Function(double fraction, String stage) onProgress,
  }) async {
    if (isCancelled?.call() ?? false) throw const _OcrCancelled();
    final primaryMode = switch (options.preprocess) {
      OcrPreprocessMode.off => OcrPreprocessMode.off,
      OcrPreprocessMode.document => OcrPreprocessMode.document,
      OcrPreprocessMode.contrast => OcrPreprocessMode.contrast,
      OcrPreprocessMode.auto => OcrPreprocessMode.contrast,
    };
    onProgress(0.15, 'Подготовка изображения');
    final primary = await _prepareImage(raw, options, primaryMode);
    if (isCancelled?.call() ?? false) throw const _OcrCancelled();
    onProgress(0.35, 'Распознавание текста');
    final first = await _attempt(primary, options, isCancelled: isCancelled);
    if (first.engineFailed) {
      return _ImageRecognition(
        text: '',
        quality: first.quality,
        width: primary.width,
        height: primary.height,
        engineFailed: true,
        confidence: null,
      );
    }
    var best = first;
    var retried = false;
    final weak =
        first.text.trim().isEmpty ||
        first.quality.isLow ||
        (first.confidence != null && first.confidence! < 60);
    if (weak && options.retryLowQuality) {
      final alternateMode = switch (options.preprocess) {
        OcrPreprocessMode.off => OcrPreprocessMode.off,
        OcrPreprocessMode.contrast => OcrPreprocessMode.document,
        OcrPreprocessMode.document => OcrPreprocessMode.contrast,
        OcrPreprocessMode.auto => OcrPreprocessMode.document,
      };
      final canChangePsm =
          first.engine == 'tesseract' || first.engine == 'mobile';
      final canRetry = alternateMode != primaryMode || canChangePsm;
      if (canRetry) {
        if (isCancelled?.call() ?? false) throw const _OcrCancelled();
        retried = true;
        onProgress(0.6, 'Повторная подготовка');
        final alternate = alternateMode == primaryMode
            ? primary
            : await _prepareImage(raw, options, alternateMode);
        if (isCancelled?.call() ?? false) throw const _OcrCancelled();
        onProgress(0.78, 'Повторное распознавание');
        final second = await _attempt(
          alternate,
          options.copyWith(psm: options.retryPsm),
          isCancelled: isCancelled,
        );
        if (!second.engineFailed && _isBetterAttempt(second, best)) {
          best = second;
        }
      }
    }
    // Auto-rotation fallback for sideways/upside-down scans (90°/180°/270°).
    if (options.autoRotate90 &&
        (best.text.trim().isEmpty || best.quality.score < 45)) {
      for (final turns in const [1, 2, 3]) {
        if (isCancelled?.call() ?? false) throw const _OcrCancelled();
        onProgress(0.84 + turns * 0.04, 'Проверка поворота ${turns * 90}°');
        final rotatedRaw = await Isolate.run(() {
          final decoded = img.decodeImage(raw);
          if (decoded == null) return null;
          final rot = ScanFilters.rotate90(decoded, turns);
          return Uint8List.fromList(img.encodeJpg(rot, quality: 92));
        });
        if (rotatedRaw == null) continue;
        final rotPrepared = await _prepareImage(rotatedRaw, options, primaryMode);
        final rotAttempt = await _attempt(
          rotPrepared,
          options,
          isCancelled: isCancelled,
        );
        if (!rotAttempt.engineFailed && _isBetterAttempt(rotAttempt, best)) {
          best = rotAttempt;
          retried = true;
          if (best.quality.score >= 75) break;
        }
      }
    }
    onProgress(1.0, 'Готово');
    return _ImageRecognition(
      text: best.text,
      quality: best.quality,
      width: best.width,
      height: best.height,
      engineFailed: best.engineFailed,
      confidence: best.confidence,
      retried: retried,
    );
  }

  bool _isBetterAttempt(_AttemptResult candidate, _AttemptResult current) {
    if (candidate.text.trim().isEmpty) return false;
    if (current.text.trim().isEmpty) return true;
    if (candidate.quality.score != current.quality.score) {
      return candidate.quality.score > current.quality.score;
    }
    final cConf = candidate.confidence;
    final curConf = current.confidence;
    if (cConf != null && curConf != null && (cConf - curConf).abs() >= 3) {
      return cConf > curConf;
    }
    if ((cConf != null) != (curConf != null)) return cConf != null;
    return _letterCount(candidate.text) > _letterCount(current.text);
  }

  Future<_AttemptResult> _attempt(
    _PreparedImage prepared,
    OcrOptions options, {
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) throw const _OcrCancelled();
    final engine = await _runEngineOnPrepared(
      prepared,
      options,
      isCancelled: isCancelled,
    );
    if (engine == null) {
      final emptyQuality = const OcrQualityEvaluator().evaluate(
        text: '',
        imageWidth: prepared.width,
        imageHeight: prepared.height,
      );
      return _AttemptResult(
        text: '',
        quality: emptyQuality,
        width: prepared.width,
        height: prepared.height,
        engineFailed: true,
      );
    }
    final text = normalizeOcrText(engine.text);
    final quality = const OcrQualityEvaluator().evaluate(
      text: text,
      meanConfidence: engine.confidence,
      imageWidth: prepared.width,
      imageHeight: prepared.height,
    );
    return _AttemptResult(
      text: text,
      quality: quality,
      width: prepared.width,
      height: prepared.height,
      engineFailed: false,
      confidence: engine.confidence,
      engine: engine.engine,
    );
  }

  Future<_EngineResult?> _runEngineOnPrepared(
    _PreparedImage prepared,
    OcrOptions options, {
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) throw const _OcrCancelled();
    final dir = await _ensureTempDir();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final file = File(p.join(dir.path, 'ocr_${stamp}_${_tempCounter++}.jpg'));
    try {
      await file.writeAsBytes(prepared.bytes, flush: true);
      if (isCancelled?.call() ?? false) throw const _OcrCancelled();
      if (_isMobile) {
        return await _runMobileTesseract(file.path, options);
      }
      final bridge = _windowsBridge;
      _EngineResult? winResult;
      String? winEmptyOrFailed;
      if (bridge != null && bridge.isSupported) {
        final raw = await _runWinRtOcr(
          file.path,
          prepared,
          language: WindowsOcrBridge.languageTagFor(
            options.normalizedLanguages,
          ),
          tempDir: dir,
        );
        if (raw == null) {
          winEmptyOrFailed = 'winrt-failed';
        } else {
          final normalized = normalizeOcrText(raw);
          if (normalized.isNotEmpty) {
            winResult = _EngineResult(text: normalized, engine: 'winrt');
          } else {
            winEmptyOrFailed = 'winrt-empty';
          }
        }
      }
      if (winResult != null) return winResult;
      final exe = await _findTesseractExecutable();
      if (exe != null) {
        final tess = await _runTesseract(file.path, options, exe: exe);
        if (tess != null) return tess;
      }
      if (winEmptyOrFailed == 'winrt-empty') {
        return const _EngineResult(text: '', engine: 'winrt');
      }
      return null;
    } finally {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
  }

  Future<_EngineResult?> _runMobileTesseract(
    String imagePath,
    OcrOptions options,
  ) async {
    try {
      final raw = await FlutterTesseractOcr.extractText(
        imagePath,
        language: options.normalizedLanguages,
        args: mobileTesseractArgs(options),
      );
      final text = normalizeOcrText(raw);
      return _EngineResult(text: text, engine: 'mobile');
    } catch (e) {
      SafeLog.warn('Tesseract plugin failed: ${e.runtimeType}', name: 'ocr');
      return null;
    }
  }

  Future<_EngineResult?> _runTesseract(
    String imagePath,
    OcrOptions options, {
    required String exe,
  }) async {
    try {
      final tessDir = await _ensureTessData();
      final result = await Process.run(
        exe,
        tesseractCliArgs(imagePath, tessDir.path, options),
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
        runInShell: false,
      );
      if (result.exitCode != 0) {
        SafeLog.warn('Tesseract exited with ${result.exitCode}', name: 'ocr');
        return null;
      }
      final parsed = parseTesseractTsv(result.stdout.toString());
      if (parsed.text.isEmpty) {
        // Some builds/configs may not emit TSV as expected; fall back to a
        // plain text pass only when the TSV output contained a recognizable
        // header but no words, otherwise return the normalized output.
        final raw = normalizeOcrText(result.stdout.toString());
        if (raw.isNotEmpty && !raw.contains('\t')) {
          return _EngineResult(text: raw, engine: 'tesseract');
        }
      }
      return _EngineResult(
        text: parsed.text,
        engine: 'tesseract',
        confidence: parsed.meanConfidence,
      );
    } catch (e) {
      SafeLog.warn('Tesseract process failed: ${e.runtimeType}', name: 'ocr');
      return null;
    }
  }

  Future<String?> _runWinRtOcr(
    String inputPath,
    _PreparedImage prepared, {
    required String language,
    required Directory tempDir,
  }) async {
    final bridge = _windowsBridge;
    if (bridge == null) return null;
    File? scaled;
    try {
      var path = inputPath;
      if (prepared.width > _winMaxImageDimension ||
          prepared.height > _winMaxImageDimension) {
        final bytes = prepared.bytes;
        final maxDim = _winMaxImageDimension;
        final resized = await Isolate.run(() {
          final decoded = img.decodeImage(bytes);
          if (decoded == null) return null;
          final ratio =
              maxDim /
              (decoded.width > decoded.height ? decoded.width : decoded.height);
          final out = img.copyResize(
            decoded,
            width: (decoded.width * ratio).round().clamp(1, maxDim),
            height: (decoded.height * ratio).round().clamp(1, maxDim),
            interpolation: img.Interpolation.average,
          );
          return Uint8List.fromList(img.encodeJpg(out, quality: 92));
        });
        if (resized == null) return null;
        scaled = File(
          p.join(
            tempDir.path,
            'winrt_${DateTime.now().microsecondsSinceEpoch}.jpg',
          ),
        );
        await scaled.writeAsBytes(resized, flush: true);
        path = scaled.path;
      }
      return await bridge.recognizeFile(File(path), language: language);
    } catch (e) {
      SafeLog.warn(
        'Windows.Media.Ocr bridge failed: ${e.runtimeType}',
        name: 'ocr',
      );
      return null;
    } finally {
      if (scaled != null) {
        try {
          if (scaled.existsSync()) scaled.deleteSync();
        } catch (_) {}
      }
    }
  }
}

/// Helper for converting a byte list to a temp file name-safe string.
String safeTempStem(String name) =>
    name.replaceAll(RegExp(r'[^A-Za-z0-9А-Яа-яЁё_-]'), '_');

/// PNG bytes for tests / previews from a [RasterPage].
Uint8List? previewPng(Uint8List jpegBytes) {
  final decoded = img.decodeImage(jpegBytes);
  if (decoded == null) return null;
  return img.encodePng(decoded);
}
