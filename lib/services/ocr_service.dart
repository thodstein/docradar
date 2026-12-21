import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../core/ocr/ocr_quality.dart';
import '../core/utils/safe_log.dart';
import 'pdf_render_service.dart';

enum OcrStatus { done, lowQuality, empty, engineUnavailable, failed }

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
  });

  final String text;
  final OcrStatus status;
  final int qualityScore;
  final String? qualityReason;
  final String? engineMessage;
  final int pageCount;
  final bool usedTextLayer;
  final int pagesProcessed;

  String get dbStatus => switch (status) {
        OcrStatus.done => 'done',
        OcrStatus.lowQuality => 'low_quality',
        OcrStatus.empty => 'empty',
        OcrStatus.engineUnavailable => 'unavailable',
        OcrStatus.failed => 'failed',
      };
}

class OcrProgress {
  const OcrProgress(this.fraction, this.stage);
  final double fraction;
  final String stage;
}

/// Offline OCR pipeline.
///
/// * PDF files with an embedded text layer are extracted directly with pdfium
///   (no OCR needed, highest fidelity).
/// * Scanned PDF pages and images go through Tesseract:
///     - Android/iOS: bundled `flutter_tesseract_ocr` with rus+eng traineddata;
///     - Windows/Linux: a local `tesseract` executable (PATH or the
///       DOCRADAR_TESSERACT environment variable) using the bundled
///       rus.traineddata/eng.traineddata.
/// * Temporary raster files live only in the vault's isolated `tmp` directory
///   and are deleted in `finally`.
class OcrService {
  OcrService({required this.tempDirProvider, this.tessDataDirProvider});

  final Future<Directory> Function() tempDirProvider;
  final Future<Directory> Function()? tessDataDirProvider;

  static const _minCharsPerPage = 40;
  static const _maxRasterPages = 40;
  static const _rasterDpi = 200.0;

  bool get _isMobile => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Whether an image-based OCR engine is reachable on this platform.
  Future<bool> get imageEngineAvailable async {
    if (_isMobile) return true;
    return await _findTesseractExecutable() != null;
  }

  Future<String?> _findTesseractExecutable() async {
    final fromEnv = Platform.environment['DOCRADAR_TESSERACT'];
    if (fromEnv != null && fromEnv.trim().isNotEmpty && File(fromEnv.trim()).existsSync()) {
      return fromEnv.trim();
    }
    try {
      final result = await Process.run(Platform.isWindows ? 'where' : 'which', ['tesseract'], runInShell: true);
      if (result.exitCode == 0) {
        final first = (result.stdout as String).split(RegExp(r'\r?\n')).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
        if (first.trim().isNotEmpty && File(first.trim()).existsSync()) return first.trim();
      }
    } catch (_) {}
    return null;
  }

  Future<Directory> _ensureTessData() async {
    final base = await (tessDataDirProvider?.call() ?? tempDirProvider());
    final dir = Directory(p.join(base.path, 'tessdata'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    for (final name in const ['rus.traineddata', 'eng.traineddata']) {
      final f = File(p.join(dir.path, name));
      if (!f.existsSync() || f.lengthSync() < 1024) {
        final data = await rootBundle.load('assets/tessdata/$name');
        await f.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      }
    }
    return dir;
  }

  /// Recognizes text from [file] (PDF or image). Never throws for engine
  /// problems: they are returned as [OcrStatus.engineUnavailable] / failed.
  Future<OcrOutcome> recognizeFile(
    File file, {
    required String filename,
    required String mimeType,
    void Function(OcrProgress progress)? onProgress,
    bool cancelled = false,
  }) async {
    try {
      if (PdfRenderService.isPdfMime(mimeType, filename)) {
        return await _recognizePdf(file, filename: filename, onProgress: onProgress);
      }
      if (PdfRenderService.isImageMime(mimeType, filename)) {
        onProgress?.call(const OcrProgress(0.1, 'Подготовка изображения'));
        return await _recognizeImageFile(file, filename: filename, onProgress: onProgress);
      }
      return const OcrOutcome(
        text: '',
        status: OcrStatus.engineUnavailable,
        qualityScore: 0,
        engineMessage: 'Распознавание поддерживается для PDF и изображений.',
      );
    } catch (e) {
      SafeLog.warn('OCR pipeline error: ${e.runtimeType}', name: 'ocr');
      return OcrOutcome(
        text: '',
        status: OcrStatus.failed,
        qualityScore: 0,
        engineMessage: 'Ошибка распознавания: ${e is FormatException ? e.message : e.runtimeType}',
      );
    }
  }

  Future<OcrOutcome> _recognizePdf(
    File file, {
    required String filename,
    void Function(OcrProgress progress)? onProgress,
  }) async {
    onProgress?.call(const OcrProgress(0.05, 'Открытие PDF'));
    final bytes = await file.readAsBytes();
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openData(bytes);
    } catch (_) {
      // Encrypted or damaged PDF: try direct raster? Can't without password.
      return const OcrOutcome(
        text: '',
        status: OcrStatus.failed,
        qualityScore: 0,
        engineMessage: 'PDF защищён паролем или повреждён — текст не извлечён.',
      );
    }
    try {
      final total = doc.pages.length;
      final pageTexts = <String>[];
      final pagesWithoutText = <int>[];
      for (var i = 0; i < total; i++) {
        final raw = await doc.pages[i].loadText();
        final text = (raw?.fullText ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
        pageTexts.add(raw?.fullText ?? '');
        final letterCount = RegExp(r'[А-Яа-яЁёA-Za-z0-9]').allMatches(text).length;
        if (letterCount < _minCharsPerPage) pagesWithoutText.add(i);
        onProgress?.call(OcrProgress(0.1 + 0.35 * (i + 1) / total, 'Чтение текстового слоя · стр. ${i + 1} из $total'));
      }
      final totalLetters = pageTexts.join().replaceAll(RegExp(r'\s+'), '').length;
      final textPages = total - pagesWithoutText.length;

      // Embedded text layer covers the document: no OCR engine needed.
      if (pagesWithoutText.isEmpty || (textPages >= total / 2 && totalLetters >= total * _minCharsPerPage && pagesWithoutText.isEmpty)) {
        final fullText = pageTexts.join('\n\n').trim();
        final quality = const OcrQualityEvaluator().evaluate(text: fullText, textLayer: true);
        onProgress?.call(const OcrProgress(1.0, 'Готово'));
        return OcrOutcome(
          text: fullText,
          status: fullText.isEmpty ? OcrStatus.empty : (quality.isLow ? OcrStatus.lowQuality : OcrStatus.done),
          qualityScore: quality.score,
          qualityReason: quality.reason,
          pageCount: total,
          usedTextLayer: true,
          pagesProcessed: total,
        );
      }

      // Some pages are scans: OCR them via Tesseract when available.
      if (!await imageEngineAvailable) {
        final partial = pageTexts.join('\n\n').trim();
        final quality = const OcrQualityEvaluator().evaluate(text: partial, textLayer: true);
        onProgress?.call(const OcrProgress(1.0, 'Движок OCR недоступен'));
        return OcrOutcome(
          text: partial,
          status: partial.isEmpty ? OcrStatus.engineUnavailable : OcrStatus.lowQuality,
          qualityScore: partial.isEmpty ? 0 : quality.score,
          qualityReason: partial.isEmpty ? null : 'Сканы без текстового слоя не распознаны: движок OCR недоступен на этом устройстве.',
          engineMessage: _unavailableMessage,
          pageCount: total,
          usedTextLayer: true,
          pagesProcessed: total,
        );
      }

      final targets = pagesWithoutText.take(_maxRasterPages).toList();
      final tmp = await tempDirProvider();
      if (!tmp.existsSync()) tmp.createSync(recursive: true);
      for (var k = 0; k < targets.length; k++) {
        final index = targets[k];
        final page = doc.pages[index];
        final scale = _rasterDpi / 72.0;
        final rendered = await page.render(
          fullWidth: (page.width * scale).clamp(200.0, 4200.0).toDouble(),
          fullHeight: (page.height * scale).clamp(200.0, 5800.0).toDouble(),
        );
        if (rendered == null) continue;
        File? tmpImage;
        try {
          final raster = PdfRenderService.encodeRendered(rendered, jpegQuality: 92);
          tmpImage = File(p.join(tmp.path, 'ocr_${DateTime.now().microsecondsSinceEpoch}_$index.jpg'));
          await tmpImage.writeAsBytes(raster.imageBytes, flush: true);
          final recognized = await _runTesseractOnImage(tmpImage.path);
          if (recognized != null && recognized.trim().isNotEmpty) {
            pageTexts[index] = recognized;
          }
        } finally {
          rendered.dispose();
          if (tmpImage != null) {
            try {
              if (tmpImage.existsSync()) tmpImage.deleteSync();
            } catch (_) {}
          }
        }
        onProgress?.call(OcrProgress(0.45 + 0.55 * (k + 1) / targets.length, 'Распознавание сканов · ${k + 1} из ${targets.length}'));
      }
      final fullText = pageTexts.join('\n\n').trim();
      final quality = const OcrQualityEvaluator().evaluate(text: fullText, textLayer: false);
      onProgress?.call(const OcrProgress(1.0, 'Готово'));
      return OcrOutcome(
        text: fullText,
        status: fullText.isEmpty ? OcrStatus.empty : (quality.isLow ? OcrStatus.lowQuality : OcrStatus.done),
        qualityScore: quality.score,
        qualityReason: quality.reason,
        pageCount: total,
        usedTextLayer: pageTexts.any((t) => t.trim().isNotEmpty) && targets.length != total,
        pagesProcessed: total,
      );
    } finally {
      await doc.dispose();
    }
  }

  Future<OcrOutcome> _recognizeImageFile(
    File file, {
    required String filename,
    void Function(OcrProgress progress)? onProgress,
  }) async {
    if (!await imageEngineAvailable) {
      return OcrOutcome(
        text: '',
        status: OcrStatus.engineUnavailable,
        qualityScore: 0,
        engineMessage: _unavailableMessage,
        pageCount: 1,
      );
    }
    File? normalized;
    File? tmpImage;
    try {
      // Normalize the image (EXIF orientation, RGB) before recognition.
      final decoded = img.decodeImage(await file.readAsBytes());
      if (decoded == null) {
        return const OcrOutcome(
          text: '',
          status: OcrStatus.failed,
          qualityScore: 0,
          engineMessage: 'Не удалось декодировать изображение.',
        );
      }
      final oriented = img.bakeOrientation(decoded);
      final tmp = await tempDirProvider();
      if (!tmp.existsSync()) tmp.createSync(recursive: true);
      tmpImage = File(p.join(tmp.path, 'ocr_${DateTime.now().microsecondsSinceEpoch}.jpg'));
      await tmpImage.writeAsBytes(img.encodeJpg(oriented, quality: 94), flush: true);
      onProgress?.call(const OcrProgress(0.3, 'Распознавание текста'));
      final recognized = await _runTesseractOnImage(tmpImage.path) ?? '';
      final quality = OcrQualityEvaluator().evaluate(
        text: recognized,
        imageWidth: oriented.width,
        imageHeight: oriented.height,
      );
      onProgress?.call(const OcrProgress(1.0, 'Готово'));
      if (recognized.trim().isEmpty) {
        return OcrOutcome(
          text: '',
          status: OcrStatus.empty,
          qualityScore: 0,
          qualityReason: OcrQualityEvaluator.lowQualityMessage,
          pageCount: 1,
          pagesProcessed: 1,
        );
      }
      return OcrOutcome(
        text: recognized,
        status: quality.isLow ? OcrStatus.lowQuality : OcrStatus.done,
        qualityScore: quality.score,
        qualityReason: quality.reason,
        pageCount: 1,
        pagesProcessed: 1,
      );
    } finally {
      for (final f in [normalized, tmpImage]) {
        if (f != null) {
          try {
            if (f.existsSync()) f.deleteSync();
          } catch (_) {}
        }
      }
    }
  }

  String get _unavailableMessage =>
      'Движок OCR недоступен на этом устройстве. Установите Tesseract в PATH (или укажите DOCRADAR_TESSERACT) '
      'либо выполняйте распознавание сканов на Android. Текстовые PDF распознаются всегда.';

  Future<String?> _runTesseractOnImage(String imagePath) async {
    if (_isMobile) {
      try {
        return await FlutterTesseractOcr.extractText(
          imagePath,
          language: 'rus+eng',
          args: {'preserve_interword_spaces': '1'},
        );
      } catch (e) {
        SafeLog.warn('Tesseract plugin failed: ${e.runtimeType}', name: 'ocr');
        return null;
      }
    }
    final exe = await _findTesseractExecutable();
    if (exe == null) return null;
    try {
      final tessDir = await _ensureTessData();
      final result = await Process.run(
        exe,
        [imagePath, 'stdout', '-l', 'rus+eng', '--tessdata-dir', tessDir.path, '--psm', '6'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
        runInShell: false,
      );
      if (result.exitCode != 0) {
        SafeLog.warn('Tesseract exited with ${result.exitCode}', name: 'ocr');
        return null;
      }
      final out = result.stdout.toString().replaceAll('\f', '\n').trim();
      return out.isEmpty ? null : out;
    } catch (e) {
      SafeLog.warn('Tesseract process failed: ${e.runtimeType}', name: 'ocr');
      return null;
    }
  }
}

/// Helper for converting a byte list to a temp file name-safe string.
String safeTempStem(String name) => name.replaceAll(RegExp(r'[^A-Za-z0-9А-Яа-яЁё_-]'), '_');

/// PNG bytes for tests / previews from a [RasterPage].
Uint8List? previewPng(Uint8List jpegBytes) {
  final decoded = img.decodeImage(jpegBytes);
  if (decoded == null) return null;
  return img.encodePng(decoded);
}
