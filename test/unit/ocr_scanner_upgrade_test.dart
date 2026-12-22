import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/settings.dart';
import 'package:docradar/core/ocr/ocr_field_parser.dart';
import 'package:docradar/core/ocr/ocr_options.dart';
import 'package:docradar/core/ocr/ocr_quality.dart';
import 'package:docradar/core/ocr/scan_filters.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/document_scanner_service.dart';
import 'package:docradar/services/ocr_service.dart';
import 'package:docradar/services/winrt_ocr_bridge.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../support/widget_harness.dart';

const _password = 'Correct-Horse-9';

Uint8List _png(img.Image im) => Uint8List.fromList(img.encodePng(im));

img.Image _colorDoc({int width = 180, int height = 120}) {
  final im = img.Image(width: width, height: height, numChannels: 3);
  img.fill(im, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(
    im,
    x1: 16,
    y1: 14,
    x2: 76,
    y2: 56,
    color: img.ColorRgb8(210, 20, 20),
  );
  img.fillRect(
    im,
    x1: 98,
    y1: 58,
    x2: 164,
    y2: 104,
    color: img.ColorRgb8(20, 60, 210),
  );
  return im;
}

img.Image _textBars({int width = 600, int height = 420}) {
  final im = img.Image(width: width, height: height, numChannels: 3);
  img.fill(im, color: img.ColorRgb8(255, 255, 255));
  for (final y in [80, 140, 200, 260, 320]) {
    img.fillRect(
      im,
      x1: 90,
      y1: y,
      x2: 510,
      y2: y + 5,
      color: img.ColorRgb8(0, 0, 0),
    );
  }
  return im;
}

Future<AppController> _unlocked(Directory root) async {
  final c = newTestController(root);
  await c.init();
  expect(await c.createVault(_password), isNotNull);
  c.acknowledgeRecoveryKey();
  return c;
}

Future<void> _dispose(AppController c) async {
  try {
    if (c.isUnlocked) await c.lock();
  } catch (_) {}
  try {
    await c.stopSyncServer();
  } catch (_) {}
  c.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ScanFilters', () {
    test('adaptive B/W whitens uneven shadowed paper and keeps ink black', () {
      final im = img.Image(width: 240, height: 120, numChannels: 3);
      for (var y = 0; y < 120; y++) {
        for (var x = 0; x < 240; x++) {
          final bg = x < 120 ? 62 : 242;
          final ink =
              (x >= 24 && x < 88 || x >= 150 && x < 214) && (y >= 36 && y < 78);
          final v = ink ? 8 : bg;
          im.setPixelRgb(x, y, v, v, v);
        }
      }
      final bw = ScanFilters.applyBw(im);
      expect(bw.width, 240);
      expect(bw.height, 120);
      final shadowPaper = bw.getPixel(8, 8);
      final brightPaper = bw.getPixel(230, 8);
      final shadowInk = bw.getPixel(40, 50);
      final brightInk = bw.getPixel(170, 50);
      expect([shadowPaper.r, shadowPaper.g, shadowPaper.b], [255, 255, 255]);
      expect([brightPaper.r, brightPaper.g, brightPaper.b], [255, 255, 255]);
      expect([shadowInk.r, shadowInk.g, shadowInk.b], [0, 0, 0]);
      expect([brightInk.r, brightInk.g, brightInk.b], [0, 0, 0]);
      for (final px in bw) {
        expect(px.r == 0 || px.r == 255, isTrue);
        expect(px.r, px.g);
        expect(px.g, px.b);
      }
    });

    test('autoCrop trims white margins around the document', () {
      final im = img.Image(width: 400, height: 300, numChannels: 3);
      img.fill(im, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        im,
        x1: 80,
        y1: 60,
        x2: 320,
        y2: 240,
        color: img.ColorRgb8(20, 20, 20),
      );
      final cropped = ScanFilters.autoCrop(im);
      expect(cropped.width, lessThan(400));
      expect(cropped.height, lessThan(300));
      expect(cropped.width, greaterThan(220));
      expect(cropped.height, greaterThan(160));
      final center = cropped.getPixel(cropped.width ~/ 2, cropped.height ~/ 2);
      expect(center.r, lessThan(60));
    });

    test('deskew estimates and removes a small baseline skew', () {
      final source = _textBars();
      expect(ScanFilters.estimateSkewAngle(source).abs(), lessThan(0.6));
      final copy = img.Image.from(source);
      copy.backgroundColor = img.ColorRgb8(255, 255, 255);
      final rotated = img.copyRotate(
        copy,
        angle: 4,
        interpolation: img.Interpolation.nearest,
      );
      final estimated = ScanFilters.estimateSkewAngle(rotated);
      expect(estimated.abs(), greaterThan(2.0));
      final fixed = ScanFilters.deskew(rotated);
      expect(ScanFilters.estimateSkewAngle(fixed).abs(), lessThan(1.0));
    });

    test(
      'prepareForOcr upscales small images and produces grayscale or B/W',
      () {
        final small = _colorDoc(width: 120, height: 80);
        final gray = ScanFilters.prepareForOcr(
          small,
          deskew: false,
          autoCrop: false,
        );
        expect(gray.width, 360);
        expect(gray.height, 240);
        final redPixel = gray.getPixel(50, 40);
        expect(redPixel.r, redPixel.g);
        expect(redPixel.g, redPixel.b);

        final bw = ScanFilters.prepareForOcr(
          small,
          deskew: false,
          autoCrop: false,
          adaptiveThreshold: true,
        );
        expect(bw.width, 360);
        for (final px in bw) {
          expect(px.r == 0 || px.r == 255, isTrue);
          expect(px.r, px.g);
          expect(px.g, px.b);
        }

        final untouched = ScanFilters.prepareForOcr(
          small,
          deskew: false,
          autoCrop: false,
          grayscale: false,
          upscale: false,
        );
        expect(untouched.width, 120);
        expect(untouched.height, 80);
        final colorPixel = untouched.getPixel(30, 25);
        expect(colorPixel.r, greaterThan(colorPixel.b + 100));
      },
    );

    test('ScanCrop clamps and rotates transforms consistently', () {
      final crop = const ScanCrop(left: 0.1, top: 0.2, width: 0.3, height: 0.4);
      final cw = crop.rotatedCw();
      expect(cw.left, closeTo(0.4, 1e-6));
      expect(cw.top, closeTo(0.1, 1e-6));
      expect(cw.width, closeTo(0.4, 1e-6));
      expect(cw.height, closeTo(0.3, 1e-6));
      final ccw = crop.rotatedCcw();
      expect(ccw.left, closeTo(0.2, 1e-6));
      expect(ccw.top, closeTo(0.6, 1e-6));
      final clamped = const ScanCrop(
        left: 0.9,
        top: 0.9,
        width: 0.5,
        height: 0.5,
      ).clamped();
      expect(clamped.left + clamped.width, lessThanOrEqualTo(1.0 + 1e-9));
      expect(clamped.top + clamped.height, lessThanOrEqualTo(1.0 + 1e-9));
      expect(clamped.width, greaterThanOrEqualTo(ScanCrop.minSize));
      expect(ScanCrop.fromJson(crop.toJson()), crop);
      expect(ScanCrop.full.isFull, isTrue);
    });

    test('integral accumulator is unsigned for >8.4 MP scans and 64-bit beyond 16 MP', () {
      // 3600x2400 (8.64 MP) overflows signed Int32 (2.15e9) but fits Uint32.
      expect(ScanFilters.shouldUseUint32Integral(3600, 2400), isTrue);
      expect(ScanFilters.shouldUseUint32Integral(4000, 4000), isTrue);
      expect(ScanFilters.shouldUseUint32Integral(5000, 5000), isFalse);
      expect(3600 * 2400 * 255, greaterThan(0x7FFFFFFF));
      expect(3600 * 2400 * 255, lessThanOrEqualTo(0xFFFFFFFF));
      final storage = Uint32List(4)
        ..[0] = 0xFFFFFFFF
        ..[1] = 0x80000000;
      expect(storage[0], 0xFFFFFFFF);
      expect(storage[1], 0x80000000);
    });
  });

  group('DocumentScannerService', () {
    test('rejects undecodable input with FormatException', () async {
      final svc = DocumentScannerService();
      final junk = Uint8List.fromList(utf8.encode('%PDF-1.4 not an image'));
      await expectLater(svc.preparePage(junk), throwsA(isA<FormatException>()));
      await expectLater(svc.processPage(junk), throwsA(isA<FormatException>()));
      await expectLater(svc.rotatePage(junk), throwsA(isA<FormatException>()));
      await expectLater(svc.buildPdf([junk]), throwsA(isA<FormatException>()));
    });

    test('preparePage keeps color original and preview; filters are non-destructive', () async {
      final svc = DocumentScannerService();
      final original = _colorDoc();
      final prepared = await svc.preparePage(
        _png(original),
        options: const ScanPageOptions(autoCrop: false, autoStraighten: false),
      );
      expect(prepared.rendered.width, original.width);
      expect(prepared.rendered.height, original.height);
      expect(prepared.rendered.previewBytes, isNotNull);
      final preview = img.decodeImage(prepared.rendered.previewBytes!)!;
      expect(
        math.max(preview.width, preview.height),
        lessThanOrEqualTo(DocumentScannerService.previewMaxDimension),
      );
      // Default filter is B/W: rendered output should have gr(a)yscale values
      // only (JPEG compression may introduce tiny chroma noise).
      final bwImage = img.decodeImage(prepared.rendered.bytes)!;
      final bwRed = bwImage.getPixel(40, 35);
      expect((bwRed.r - bwRed.g).abs(), lessThan(8));
      expect((bwRed.g - bwRed.b).abs(), lessThan(8));
      // The stored original still contains the red block.
      final stored = img.decodeImage(prepared.original.bytes)!;
      final storedRed = stored.getPixel(40, 35);
      expect(storedRed.r, greaterThan(storedRed.b + 100));

      final color = await svc.renderPage(
        prepared.original.bytes,
        options: const ScanPageOptions(
          filter: ScanFilterMode.color,
          autoCrop: false,
          autoStraighten: false,
        ),
      );
      final colorImage = img.decodeImage(color.bytes)!;
      var hasRed = false;
      var hasBlue = false;
      for (final px in colorImage) {
        if (px.r > px.g + 80 && px.r > px.b + 80) hasRed = true;
        if (px.b > px.r + 80 && px.b > px.g + 40) hasBlue = true;
      }
      expect(hasRed, isTrue);
      expect(hasBlue, isTrue);

      final gray = await svc.renderPage(
        prepared.original.bytes,
        options: const ScanPageOptions(
          filter: ScanFilterMode.gray,
          autoCrop: false,
          autoStraighten: false,
        ),
      );
      final grayImage = img.decodeImage(gray.bytes)!;
      final grayPixel = grayImage.getPixel(40, 35);
      expect((grayPixel.r - grayPixel.b).abs(), lessThan(8));
    });

    test(
      'renderPage rotates clockwise and crops normalized rectangles',
      () async {
        final svc = DocumentScannerService();
        final source = img.Image(width: 40, height: 20, numChannels: 3);
        img.fill(source, color: img.ColorRgb8(255, 255, 255));
        img.fillRect(
          source,
          x1: 0,
          y1: 0,
          x2: 5,
          y2: 5,
          color: img.ColorRgb8(220, 20, 20),
        );
        final prepared = await svc.preparePage(
          _png(source),
          options: const ScanPageOptions(
            filter: ScanFilterMode.original,
            autoCrop: false,
            autoStraighten: false,
          ),
        );
        final rotated = await svc.renderPage(
          prepared.original.bytes,
          options: const ScanPageOptions(
            filter: ScanFilterMode.original,
            autoCrop: false,
            autoStraighten: false,
            quarterTurns: 1,
          ),
        );
        expect(rotated.width, 20);
        expect(rotated.height, 40);
        final rotatedImage = img.decodeImage(rotated.bytes)!;
        final marker = rotatedImage.getPixel(17, 2);
        expect(marker.r, greaterThan(150));
        expect(marker.g, lessThan(110));

        final cropped = await svc.renderPage(
          prepared.original.bytes,
          options: const ScanPageOptions(
            filter: ScanFilterMode.original,
            autoCrop: false,
            autoStraighten: false,
            crop: ScanCrop(left: 0.25, top: 0.25, width: 0.5, height: 0.5),
          ),
        );
        expect(cropped.width, 20);
        expect(cropped.height, 10);
        expect(cropped.previewBytes, isNotNull);

        final directRotate = await svc.rotatePage(prepared.rendered.bytes);
        expect(directRotate.width, 20);
        expect(directRotate.height, 40);
      },
    );

    test('picked source deletion policy protects user files', () {
      final root = Directory.systemTemp.path;
      final cache = p.join(root, 'docradar_cache');
      final inside = p.join(cache, 'copy.jpg');
      final outside = p.join(root, 'user_photos', 'IMG_1.jpg');
      expect(
        DocumentScannerService.shouldDeletePickedSource(
          path: inside,
          appCacheRoot: cache,
          fromCamera: false,
        ),
        isTrue,
      );
      expect(
        DocumentScannerService.shouldDeletePickedSource(
          path: outside,
          appCacheRoot: cache,
          fromCamera: false,
        ),
        isFalse,
      );
      expect(
        DocumentScannerService.shouldDeletePickedSource(
          path: outside,
          appCacheRoot: null,
          fromCamera: false,
        ),
        isFalse,
      );
      expect(
        DocumentScannerService.shouldDeletePickedSource(
          path: outside,
          appCacheRoot: cache,
          fromCamera: true,
        ),
        isTrue,
      );
      // Desktop never cleans cache candidates even if the root matched.
      expect(
        DocumentScannerService.shouldDeletePickedSource(
          path: inside,
          appCacheRoot: cache,
          fromCamera: false,
          allowCacheCleanup: false,
        ),
        isFalse,
      );
      expect(
        DocumentScannerService.shouldDeletePickedSource(
          path: cache,
          appCacheRoot: cache,
          fromCamera: false,
        ),
        isFalse,
      );
      expect(DocumentScannerService.isSupportedImageFilename('a.JPG'), isTrue);
      expect(DocumentScannerService.isSupportedImageFilename('a.png'), isTrue);
      expect(DocumentScannerService.isSupportedImageFilename('a.tiff'), isTrue);
      expect(DocumentScannerService.isSupportedImageFilename('a.pdf'), isFalse);
      expect(
        DocumentScannerService.isSupportedImageFilename('a.heic'),
        isFalse,
      );
    });
  });

  group('OcrFieldParser upgrades', () {
    final parser = OcrFieldParser();

    test('validates INN, OGRN, SNILS, VIN, KPP, BIK and bank accounts', () {
      expect(OcrFieldParser.isValidInn('7707083893'), isTrue);
      expect(OcrFieldParser.isValidInn('500100732259'), isTrue);
      expect(OcrFieldParser.isValidInn('7707083894'), isFalse);
      expect(OcrFieldParser.isValidOgrn('1027700132195'), isTrue);
      expect(OcrFieldParser.isValidOgrn('1027700132196'), isFalse);
      expect(OcrFieldParser.isValidSnils('112-233-445 95'), isTrue);
      expect(OcrFieldParser.isValidSnils('112-233-445 94'), isFalse);
      expect(OcrFieldParser.formatSnils('11223344595'), '112-233-445 95');
      expect(OcrFieldParser.isValidVin('XTA210990Y2766389'), isTrue);
      expect(OcrFieldParser.isValidVin('XTA210990I2766389'), isFalse);
      expect(OcrFieldParser.isValidKpp('770701001'), isTrue);
      expect(OcrFieldParser.isValidKpp('7707АБ001'), isTrue);
      expect(OcrFieldParser.isValidKpp('7707А001'), isFalse);
      expect(OcrFieldParser.isValidBik('044525225'), isTrue);
      expect(OcrFieldParser.isValidBik('123456789'), isFalse);
      expect(OcrFieldParser.isValidBankAccount('40702810900000012345'), isTrue);
    });

    test('extracts verified requisites and skips wrong checksums', () {
      const text = '''
ООО «Ромашка»
ИНН 7707083894
ИНН 7707083893
ОГРН 1027700132195
КПП 770701001
СНИЛС 112-233-445 95
Дата рождения: 01/02/1990
БИК 044525225
Расчётный счёт: 40702810900000012345
VIN: XTA210990Y2766389
Госномер: А123ВС 77
Серия 45 12 №123456
''';
      final s = parser.parse(text, today: DateTime(2026, 3, 1));
      expect(s.inn, '7707083893');
      expect(s.ogrn, '1027700132195');
      expect(s.kpp, '770701001');
      expect(s.snils, '112-233-445 95');
      expect(s.birthDate, DateTime(1990, 2, 1));
      expect(s.bik, '044525225');
      expect(s.bankAccount, '40702810900000012345');
      expect(s.vin, 'XTA210990Y2766389');
      expect(s.vehiclePlate, 'А123ВС77');
      expect(s.passportSeriesNumber, '4512 123456');
      expect(s.chips.map((c) => c.field), containsAll(['snils', 'kpp', 'bik']));
    });

    test(
      'parses numeric/slash dates, explicit due labels and relative anchors',
      () {
        final issue = parser.parse(
          'Дата выдачи: 12/02/2026\nСрок исполнения: 15-04-2026',
          today: DateTime(2026, 3, 1),
        );
        expect(issue.issueDate, DateTime(2026, 2, 12));
        expect(issue.dueDate, DateTime(2026, 4, 15));

        final relative = parser.parse(
          'Получено: 01.03.2026\nОтветить в течение 30 календарных дней',
          today: DateTime(2026, 3, 1),
        );
        expect(relative.calendarDaysCount, 30);
        expect(relative.deadlineMode, 'calendar');
        expect(relative.dueDate, DateTime(2026, 3, 31));
      },
    );

    test('template detection works for Russian word forms and avoids false passport', () {
      String? templateOf(String text) =>
          parser.parse(text, today: DateTime(2026, 3, 1)).suggestedTemplateId;
      expect(
        templateOf('ЗАГРАНИЧНЫЙ ПАСПОРТ ГРАЖДАНИНА РФ\nВыдан 01.02.2026'),
        'tpl_intl_passport',
      );
      expect(
        templateOf('ВОДИТЕЛЬСКОЕ УДОСТОВЕРЕНИЕ\nВыдано 01.02.2026'),
        'tpl_driver',
      );
      expect(templateOf('ГАРАНТИЙНЫЙ ТАЛОН\nДата 01.02.2026'), 'tpl_warranty');
      expect(
        templateOf('МЕДИЦИНСКАЯ СПРАВКА\nВыдана 01.02.2026'),
        'tpl_medical',
      );
      expect(
        templateOf('ТЕХНИЧЕСКИЙ ОСМОТР\nПроведён 01.02.2026'),
        'tpl_verification',
      );
      expect(
        templateOf('ПОВЕРКА СЧЁТЧИКА\nДата 01.02.2026'),
        'tpl_verification',
      );
      expect(templateOf('ПРЕДПИСАНИЕ №77-А'), 'tpl_prescription');
      expect(templateOf('ПАСПОРТ ТРАНСПОРТНОГО СРЕДСТВА'), isNull);
    });
  });

  group('OcrQualityEvaluator upgrades', () {
    const evaluator = OcrQualityEvaluator();
    const russianText =
        'Предписание № 77-А выдано государственной инспекцией труда обществу с ограниченной ответственностью «Ромашка». '
        'Срок исполнения: 15.04.2026. Необходимо устранить нарушения и представить подтверждающие документы.';

    test(
      'cyrillic lexical words are recognized and confidence is 0..100 aware',
      () {
        final withoutConfidence = evaluator.evaluate(text: russianText);
        expect(withoutConfidence.isLow, isFalse);
        final high = evaluator.evaluate(text: russianText, meanConfidence: 92);
        final low = evaluator.evaluate(text: russianText, meanConfidence: 20);
        final fraction = evaluator.evaluate(
          text: russianText,
          meanConfidence: 0.92,
        );
        expect(high.score, greaterThan(low.score));
        expect((high.score - fraction.score).abs(), lessThanOrEqualTo(1));
        final gibberish = evaluator.evaluate(
          text: r'### @@@ $$$ %%% ~~~~ 12345',
          meanConfidence: 10,
          imageWidth: 300,
          imageHeight: 300,
        );
        expect(gibberish.isLow, isTrue);
        expect(gibberish.score, lessThan(40));
      },
    );
  });

  group('OcrOptions & AppSettings', () {
    test('options normalize, serialize and round-trip', () {
      const defaults = OcrOptions();
      expect(defaults.normalizedLanguages, 'rus+eng');
      expect(defaults.normalizedPsm, 6);
      expect(defaults.retryPsm, 3);
      final bad = const OcrOptions(
        languages: 'deu',
        psm: 99,
        maxRasterPages: 0,
        rasterDpi: 10,
        jpegQuality: 1,
      );
      expect(bad.normalizedLanguages, 'rus+eng');
      expect(bad.normalizedPsm, 6);
      expect(bad.normalizedMaxRasterPages, 1);
      expect(bad.normalizedRasterDpi, 150);
      expect(bad.normalizedJpegQuality, 70);
      final custom = const OcrOptions(
        languages: 'eng',
        psm: 11,
        preprocess: OcrPreprocessMode.document,
        autoCrop: false,
        deskew: false,
        retryLowQuality: false,
        maxRasterPages: 80,
        rasterDpi: 300,
      );
      expect(OcrOptions.fromJson(custom.toJson()), custom);
      expect(OcrOptions.fromJson(const {}).languages, 'rus+eng');
      expect(OcrPreprocessModeX.parse('document'), OcrPreprocessMode.document);
      expect(OcrPreprocessModeX.parse('nonsense'), OcrPreprocessMode.auto);
    });

    test(
      'AppSettings persists OCR and scanner preferences with safe defaults',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_settings_ocr_',
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final file = File(p.join(root.path, 'settings.json'));
        final s = AppSettings()
          ..ocrLanguage = 'rus'
          ..ocrPsm = 11
          ..ocrPreprocess = 'document'
          ..ocrAutoCrop = false
          ..ocrDeskew = false
          ..ocrRetryLowQuality = false
          ..ocrMaxPages = 80
          ..ocrRasterDpi = 300
          ..ocrAutoOnImport = false
          ..scanDefaultFilter = 'color'
          ..scanAutoCrop = false
          ..scanAutoStraighten = false;
        expect(s.ocrOptions.languages, 'rus');
        expect(s.ocrOptions.psm, 11);
        expect(s.ocrOptions.preprocess, OcrPreprocessMode.document);
        expect(s.ocrOptions.retryLowQuality, isFalse);
        expect(s.ocrOptions.maxRasterPages, 80);
        await s.save(file);
        final loaded = AppSettings.load(file);
        expect(loaded.ocrLanguage, 'rus');
        expect(loaded.ocrPsm, 11);
        expect(loaded.ocrPreprocess, 'document');
        expect(loaded.ocrAutoCrop, isFalse);
        expect(loaded.ocrDeskew, isFalse);
        expect(loaded.ocrRetryLowQuality, isFalse);
        expect(loaded.ocrMaxPages, 80);
        expect(loaded.ocrRasterDpi, 300);
        expect(loaded.ocrAutoOnImport, isFalse);
        expect(loaded.scanDefaultFilter, 'color');
        expect(loaded.scanAutoCrop, isFalse);
        expect(loaded.scanAutoStraighten, isFalse);
        final old = AppSettings.fromJson({
          'ocr_language': 'bad',
          'ocr_psm': 99,
          'ocr_preprocess': 'bad',
          'scan_default_filter': 'bad',
        });
        expect(old.ocrLanguage, 'rus+eng');
        expect(old.ocrPsm, 6);
        expect(old.ocrPreprocess, 'auto');
        expect(old.scanDefaultFilter, 'bw');
        expect(old.ocrAutoOnImport, isTrue);
      },
    );
  });

  group('OcrService helpers', () {
    test('normalizes OCR text and parses Tesseract TSV confidence', () {
      expect(
        OcrService.normalizeOcrText(
          '\uFEFFДоговор\r\n  Строка 1   \rСтрока 2\f\f\f\fСтрока 3\u0007 ',
        ),
        'Договор\n  Строка 1\nСтрока 2\n\nСтрока 3',
      );
      const tsv =
          'level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext\n'
          '5\t1\t1\t1\t1\t1\t0\t0\t10\t10\t90\tИНН\n'
          '5\t1\t1\t1\t1\t2\t20\t0\t10\t10\t-1\t7707083893\n'
          '5\t1\t1\t1\t2\t1\t0\t20\t10\t10\t95\tДоговор\n'
          '5\t1\t1\t2\t1\t1\t0\t40\t10\t10\t80\tВторой\n';
      final parsed = OcrService.parseTesseractTsv(tsv);
      expect(parsed.text, contains('ИНН 7707083893'));
      expect(parsed.text, contains('Договор'));
      expect(parsed.text, contains('\n\nВторой'));
      // Weighted: (90*3 + 95*7 + 80*6) / (3 + 7 + 6) = 88.44.
      expect(parsed.meanConfidence, closeTo(88.44, 0.1));
      expect(OcrService.parseTesseractTsv('').text, isEmpty);
      expect(OcrService.parseTesseractTsv('').meanConfidence, isNull);
    });

    test('builds engine args and Windows language tags from options', () {
      const opts = OcrOptions(languages: 'rus', psm: 3);
      final cli = OcrService.tesseractCliArgs(
        r'C:\tmp\img.jpg',
        r'C:\app\tessdata',
        opts,
      );
      expect(cli, containsAll(['-l', 'rus', '--psm', '3', 'tsv']));
      expect(cli, contains('--tessdata-dir'));
      expect(cli.first, r'C:\tmp\img.jpg');
      final mobile = OcrService.mobileTesseractArgs(opts);
      expect(mobile['psm'], '3');
      expect(mobile['preserve_interword_spaces'], '1');
      expect(
        OcrService.mobileTesseractArgs(opts, psmOverride: 11)['psm'],
        '11',
      );
      expect(WindowsOcrBridge.languageTagFor('rus+eng'), 'ru-RU');
      expect(WindowsOcrBridge.languageTagFor('rus'), 'ru-RU');
      expect(WindowsOcrBridge.languageTagFor('eng'), 'en-US');
    });

    test(
      'plain text files are extracted offline and cancellation is respected',
      () async {
        final root = Directory.systemTemp.createTempSync('docradar_ocr_txt_');
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final tmp = Directory(p.join(root.path, 'tmp'))..createSync();
        final svc = OcrService(tempDirProvider: () async => tmp);
        final txt = File(p.join(root.path, 'note.txt'))
          ..writeAsStringSync(
            'Договор аренды помещения № 15 от 01.02.2026. Срок действия до 31.12.2026. Арендодатель: ООО Ромашка.',
          );
        final outcome = await svc.recognizeFile(
          txt,
          filename: 'note.txt',
          mimeType: 'text/plain',
        );
        expect(outcome.status, OcrStatus.done);
        expect(outcome.usedTextLayer, isTrue);
        expect(outcome.text, contains('Договор аренды'));
        expect(outcome.qualityScore, greaterThanOrEqualTo(40));

        final cancelled = await svc.recognizeFile(
          txt,
          filename: 'note.txt',
          mimeType: 'text/plain',
          isCancelled: () => true,
        );
        expect(cancelled.status, OcrStatus.cancelled);
        expect(cancelled.text, isEmpty);
      },
    );

    test('Windows WinRT pipeline retries low-quality pass and cleans temp files', () async {
      if (!Platform.isWindows) return;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final root = Directory.systemTemp.createTempSync('docradar_ocr_winrt_');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final tmp = Directory(p.join(root.path, 'tmp'))..createSync();
      var calls = 0;
      const recognizedText =
          'Договор аренды помещения № 15 от 01.02.2026. Срок действия до 31.12.2026. Арендодатель: ООО Ромашка. Арендатор: Петров Пётр Петрович.';
      final bridge = WindowsOcrBridge(
        runProcess: (exe, args, env) async {
          calls++;
          final out = File(env['DOCRADAR_OCR_OUT']!);
          out.writeAsStringSync(calls == 1 ? '' : recognizedText, flush: true);
          return ProcessResult(0, 0, '', '');
        },
      );
      final svc = OcrService(
        tempDirProvider: () async => tmp,
        winOcrBridge: bridge,
      );
      final source = File(p.join(root.path, 'page.png'))
        ..writeAsBytesSync(_png(_colorDoc()));
      final outcome = await svc.recognizeFile(
        source,
        filename: 'page.png',
        mimeType: 'image/png',
        options: const OcrOptions(retryLowQuality: true),
      );
      expect(calls, 2);
      expect(outcome.retried, isTrue);
      expect(outcome.text, contains('Договор аренды'));
      expect(outcome.status, anyOf(OcrStatus.done, OcrStatus.lowQuality));
      expect(
        tmp.listSync().where(
          (e) =>
              p.basename(e.path).startsWith('ocr_') ||
              p.basename(e.path).startsWith('winrt_') ||
              e.path.endsWith('.ocr.txt'),
        ),
        isEmpty,
      );

      // Cancellation before recognition returns cancelled without leaks.
      final cancelled = await svc.recognizeFile(
        source,
        filename: 'page.png',
        mimeType: 'image/png',
        isCancelled: () => true,
      );
      expect(cancelled.status, OcrStatus.cancelled);
    });

    test('WinRT bridge timeout removes a late sibling OCR text file', () async {
      if (!Platform.isWindows) return;
      final dir = Directory.systemTemp.createTempSync('docradar_ocr_timeout_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final image = File(p.join(dir.path, 'page.png'))
        ..writeAsBytesSync([1, 2, 3]);
      final bridge = WindowsOcrBridge(
        timeout: const Duration(milliseconds: 20),
        runProcess: (exe, args, env) {
          File(env['DOCRADAR_OCR_OUT']!).writeAsStringSync('late text');
          return Completer<ProcessResult>().future;
        },
      );
      expect(await bridge.recognizeFile(image), isNull);
      expect(File('${image.path}.ocr.txt').existsSync(), isFalse);
    });

    test(
      'PDF text layer is extracted and raster page limits are reported',
      () async {
        if (!Platform.isWindows) return;
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final root = Directory.systemTemp.createTempSync('docradar_ocr_pdf_');
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final tmp = Directory(p.join(root.path, 'tmp'))..createSync();
        final svc = OcrService(tempDirProvider: () async => tmp);

        // 1) PDF with a real text layer: extracted via pdfrx without OCR.
        final textPdf = pw.Document();
        textPdf.addPage(
          pw.Page(
            pageFormat: const PdfPageFormat(300, 400),
            build: (_) => pw.Text(
              'Contract number 123 dated 01.02.2026. '
              'The parties agree to provide documents before 31.12.2026. '
              'This page intentionally contains enough embedded text layer characters.',
              style: const pw.TextStyle(fontSize: 16),
            ),
          ),
        );
        final textFile = File(p.join(root.path, 'text.pdf'))
          ..writeAsBytesSync(await textPdf.save());
        final textOutcome = await svc.recognizeFile(
          textFile,
          filename: 'text.pdf',
          mimeType: 'application/pdf',
        );
        expect(textOutcome.usedTextLayer, isTrue);
        expect(textOutcome.text, contains('Contract number 123'));
        expect(textOutcome.pageCount, 1);
        expect(textOutcome.status, isNot(OcrStatus.failed));

        // 2) Two image-only pages with maxRasterPages=1 and fake WinRT text.
        final scanPdf = pw.Document();
        final scanImage = pw.MemoryImage(_png(_colorDoc()));
        for (var i = 0; i < 2; i++) {
          scanPdf.addPage(
            pw.Page(
              pageFormat: const PdfPageFormat(300, 400),
              build: (_) =>
                  pw.Center(child: pw.Image(scanImage, fit: pw.BoxFit.contain)),
            ),
          );
        }
        final scanFile = File(p.join(root.path, 'scan.pdf'))
          ..writeAsBytesSync(await scanPdf.save());
        final fakeBridge = WindowsOcrBridge(
          runProcess: (exe, args, env) async {
            File(env['DOCRADAR_OCR_OUT']!).writeAsStringSync(
              'Договор аренды помещения № 15 от 01.02.2026. '
              'Срок действия до 31.12.2026. Арендодатель: ООО Ромашка.',
              flush: true,
            );
            return ProcessResult(0, 0, '', '');
          },
        );
        final scanSvc = OcrService(
          tempDirProvider: () async => tmp,
          winOcrBridge: fakeBridge,
        );
        final scanOutcome = await scanSvc.recognizeFile(
          scanFile,
          filename: 'scan.pdf',
          mimeType: 'application/pdf',
          options: const OcrOptions(maxRasterPages: 1, retryLowQuality: false),
        );
        expect(scanOutcome.usedTextLayer, isFalse);
        expect(scanOutcome.pageCount, 2);
        expect(scanOutcome.pagesSkipped, 1);
        expect(scanOutcome.text, contains('Договор аренды'));
        expect(scanOutcome.engineMessage, contains('первые 1 из 2'));
        expect(scanOutcome.status, anyOf(OcrStatus.done, OcrStatus.lowQuality));
        expect(
          tmp.listSync().where(
            (e) =>
                p.basename(e.path).startsWith('ocr_') ||
                p.basename(e.path).startsWith('winrt_') ||
                e.path.endsWith('.ocr.txt'),
          ),
          isEmpty,
        );
      },
    );
  });

  group('Controller OCR queue & temp isolation', () {
    test('queue summary, manual text edit and OCR auto-import toggle', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_ctrl_ocr_queue_',
      );
      final c = await _unlocked(root);
      addTearDown(() async {
        await _dispose(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      const goodText =
          'Договор аренды помещения № 15 от 01.02.2026. Срок действия до 31.12.2026. '
          'Арендодатель: ООО Ромашка. Арендатор: Петров Пётр Петрович. ИНН 7707083893.';
      final doc = await c.repo.createDocument(
        const DocumentDraft(title: 'OCR queue doc', isInbox: true),
      );
      final added = await c.repo.addAttachmentBytes(
        doc.id,
        Uint8List.fromList(utf8.encode(goodText)),
        filename: 'scan.txt',
      );
      final attId = added.attachment!.id;
      await c.refresh();
      expect(c.pendingOcrAttachments.map((a) => a.id), contains(attId));
      final summary = await c.runPendingOcrQueue();
      expect(summary.processed, 1);
      expect(summary.recognized, 1);
      expect(summary.remaining, 0);
      expect(summary.messageRu, contains('распознано: 1'));
      await c.refresh();
      expect(c.pendingOcrAttachments, isEmpty);
      expect(c.ocrRunningIds, isEmpty);
      expect(c.ocrProgressByAttachment, isEmpty);

      final manual = await c.updateOcrTextManually(
        attId,
        'Правка текста OCR: договор № 15, ИНН 7707083893.',
      );
      expect(manual, isNotNull);
      expect(manual!.outcome.text, contains('Правка текста OCR'));
      expect(manual.outcome.qualityScore, greaterThan(0));
      final suggestions = manual.suggestions;
      expect(suggestions?.inn, '7707083893');
      if (suggestions != null) {
        await c.applyOcrSuggestions(doc.id, suggestions);
        final updatedView = await c.repo.loadView(doc.id);
        expect(updatedView, isNotNull);
        final fields = jsonDecode(
          updatedView!.doc.customFieldsJson,
        ) as Map<String, dynamic>;
        expect(fields['inn'], '7707083893');
        final searchable = c.repo.searchableText(updatedView);
        expect(searchable, contains('7707083893'));
      }
      final saved = await c.repo.readOcrText(
        (await c.repo.loadView(doc.id))!.attachments
            .firstWhere((a) => a.id == attId),
      );
      expect(saved, contains('Правка текста OCR'));

      // OCR auto-on-import can be disabled: import leaves attachment pending.
      await c.updateSettings((s) => s.ocrAutoOnImport = false);
      final tmpDir = Directory.systemTemp.createTempSync(
        'docradar_import_ocr_',
      );
      addTearDown(() {
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final pngFile = File(p.join(tmpDir.path, 'скан для OCR.png'))
        ..writeAsBytesSync(_png(_colorDoc()));
      final results = await c.importFiles([pngFile], toInbox: true);
      expect(results, hasLength(1));
      expect(results.single.status, 'imported');
      expect(results.single.ocrStatus, 'pending');
      expect(results.single.message, contains('OCR отложен'));
      await c.refresh();
      expect(c.pendingOcrAttachments, isNotEmpty);
    });

    test(
      'adding an attachment to an existing document runs OCR immediately',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_ctrl_attach_ocr_',
        );
        final c = await _unlocked(root);
        addTearDown(() async {
          await _dispose(c);
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final pickDir = Directory.systemTemp.createTempSync(
          'docradar_attach_ocr_',
        );
        addTearDown(() {
          try {
            pickDir.deleteSync(recursive: true);
          } catch (_) {}
        });
        final doc = await c.repo.createDocument(
          const DocumentDraft(title: 'Existing card'),
        );
        await c.refresh();
        final file = File(p.join(pickDir.path, 'заметка.txt'))
          ..writeAsStringSync(
            'Договор аренды помещения № 15 от 01.02.2026. Срок действия до 31.12.2026. '
            'Арендодатель: ООО Ромашка. ИНН 7707083893.',
          );
        final results = await c.addAttachmentsToDocument(doc.id, [file]);
        expect(results, hasLength(1));
        expect(results.single.status, 'imported');
        expect(results.single.ocrStatus, 'done');
        expect(results.single.qualityScore, greaterThanOrEqualTo(40));
        expect(results.single.suggestions?.inn, '7707083893');
        final view = await c.repo.loadView(doc.id);
        expect(view, isNotNull);
        expect(view!.attachments, hasLength(1));
        expect(view.attachments.first.ocrStatus, 'done');
        final stored = await c.repo.readOcrText(view.attachments.first);
        expect(stored, contains('Договор аренды'));
      },
    );

    test('rerun preserves existing OCR text when new recognition is empty', () async {
      if (Platform.isWindows) {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
      }
      final root = Directory.systemTemp.createTempSync(
        'docradar_ctrl_ocr_pres_',
      );
      final c = await _unlocked(root);
      addTearDown(() async {
        await _dispose(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final textDir = Directory.systemTemp.createTempSync('docradar_fake_ocr_');
      addTearDown(() {
        try {
          textDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      // Inject an OCR service whose engines return no text (fake WinRT on
      // Windows, no Tesseract on Linux) while keeping temp files in vault/tmp.
      final fakeBridge = WindowsOcrBridge(
        runProcess: (exe, args, env) async {
          File(env['DOCRADAR_OCR_OUT']!).writeAsStringSync('', flush: true);
          return ProcessResult(0, 0, '', '');
        },
      );
      c.ocr = OcrService(
        tempDirProvider: () async => c.vault.tempDir,
        tessDataDirProvider: () async => c.appDir,
        winOcrBridge: Platform.isWindows ? fakeBridge : null,
      );

      final doc = await c.repo.createDocument(
        const DocumentDraft(title: 'Preserve OCR', isInbox: true),
      );
      final attRes = await c.repo.addAttachmentBytes(
        doc.id,
        _png(_colorDoc()),
        filename: 'scan.png',
      );
      final attId = attRes.attachment!.id;
      const oldText =
          'Старый хороший текст OCR: Договор № 15 от 01.02.2026, ИНН 7707083893.';
      await c.repo.updateAttachmentOcr(
        attId,
        ocrText: oldText,
        qualityScore: 88,
        status: 'done',
      );
      await c.refresh();
      final job = await c.runOcrForAttachment(attId);
      expect(job, isNotNull);
      expect(job!.outcome.preservedExistingText, isTrue);
      expect(job.outcome.text, oldText);
      expect(job.outcome.engineMessage, contains('Сохранён прежний текст'));
      final updated = (await c.repo.loadView(doc.id))!.attachments
          .firstWhere((a) => a.id == attId);
      expect(updated.ocrStatus, 'done');
      expect(updated.ocrQualityScore, 88);
      final stored = await c.repo.readOcrText(updated);
      expect(stored, oldText);
      expect(c.ocrRunningIds, isEmpty);
      expect(c.ocrProgressByAttachment, isEmpty);

      // No plaintext OCR scratch files survive in the vault root or tmp dir.
      final vaultRootNames = c.vaultDir
          .listSync()
          .map((e) => p.basename(e.path))
          .toList();
      expect(
        vaultRootNames.where(
          (n) =>
              n.startsWith('ocr_') ||
              n.startsWith('winrt_') ||
              n.endsWith('.ocr.txt'),
        ),
        isEmpty,
      );
      if (c.vault.tempDir.existsSync()) {
        expect(
          c.vault.tempDir.listSync().where(
            (e) =>
                p.basename(e.path).startsWith('ocr_') ||
                p.basename(e.path).startsWith('winrt_') ||
                e.path.endsWith('.ocr.txt'),
          ),
          isEmpty,
        );
      }
    });
  });
}
