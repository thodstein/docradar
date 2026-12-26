import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/core/archive/auto_router/ai_document_router.dart';
import 'package:docradar/core/ocr/ocr_field_parser.dart';
import 'package:docradar/core/ocr/ocr_options.dart';
import 'package:docradar/core/ocr/scan_filters.dart';
import 'package:docradar/services/document_scanner_service.dart';
import 'package:docradar/services/winrt_ocr_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('Scanner 2.0 (ScanFilters & DocumentScannerService)', () {
    test('removeShadows normalizes uneven lighting while keeping image valid', () {
      final src = img.Image(width: 80, height: 80);
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 80; x++) {
          final bg = x < 40 ? 110 : 230;
          src.setPixelRgb(x, y, bg, bg, bg);
        }
      }
      final flat = ScanFilters.removeShadows(src);
      expect(flat.width, 80);
      expect(flat.height, 80);
      final leftLum = flat.getPixel(10, 40).r.toInt();
      final rightLum = flat.getPixel(70, 40).r.toInt();
      expect((leftLum - rightLum).abs(), lessThan(40));
    });

    test('applyStamps preserves blue stamp ink while whitening background and darkening text', () {
      final src = img.Image(width: 60, height: 60);
      img.fill(src, color: img.ColorRgb8(215, 215, 210)); // light gray paper
      // Dark neutral text pixel
      src.setPixelRgb(10, 10, 40, 40, 40);
      // Blue ink stamp pixel
      src.setPixelRgb(30, 30, 20, 40, 200);
      final out = ScanFilters.applyStamps(src);
      final bg = out.getPixel(50, 50);
      final text = out.getPixel(10, 10);
      final stamp = out.getPixel(30, 30);
      expect(bg.r, greaterThan(235));
      expect(bg.g, greaterThan(235));
      expect(bg.b, greaterThan(235));
      expect(text.r, lessThan(80));
      // Blue stamp channel dominates red/green!
      expect(stamp.b, greaterThan(stamp.r + 40));
      expect(stamp.b, greaterThan(stamp.g + 40));
    });

    test('splitDoublePage splits a landscape spread into two vertical halves', () {
      final spread = img.Image(width: 200, height: 100);
      final (left, right) = ScanFilters.splitDoublePage(spread);
      expect(left.width, 100);
      expect(left.height, 100);
      expect(right.width, 100);
      expect(right.height, 100);
    });

    test('detectDocumentQuadByEdges detects a dark-bordered sheet on light desk', () {
      final canvas = img.Image(width: 200, height: 200);
      img.fill(canvas, color: img.ColorRgb8(230, 230, 230));
      img.fillRect(
        canvas,
        x1: 30,
        y1: 25,
        x2: 170,
        y2: 175,
        color: img.ColorRgb8(255, 255, 255),
      );
      img.drawRect(
        canvas,
        x1: 30,
        y1: 25,
        x2: 170,
        y2: 175,
        color: img.ColorRgb8(70, 70, 70),
        thickness: 3,
      );
      final quad = ScanFilters.detectDocumentQuadByEdges(canvas);
      expect(quad, isNotNull);
      expect(quad!.area, greaterThan(0.3));
      expect(quad.area, lessThan(0.9));
    });

    test('buildPdf supports presets and embedded searchable Cyrillic text layer', () async {
      final svc = DocumentScannerService();
      final page = img.Image(width: 240, height: 320);
      img.fill(page, color: img.ColorRgb8(255, 255, 255));
      final jpg = Uint8List.fromList(img.encodeJpg(page, quality: 90));
      final fontFile = File('assets/fonts/Roboto-Regular.ttf');
      final fontBytes = fontFile.existsSync() ? fontFile.readAsBytesSync() : null;

      final pdf = await svc.buildPdf(
        [jpg],
        title: 'Тестовый скан',
        preset: ScanPdfPreset.compact,
        ocrPageTexts: const ['Договор поставки оборудования №45'],
        ttfFontBytes: fontBytes,
      );
      expect(pdf.length, greaterThan(500));
      expect(utf8.decode(pdf.sublist(0, 5)), '%PDF-');
      expect(
        DocumentScannerService.suggestScanTitle('\n  \nДоговор №45 от 12.03.2026\nТекст'),
        'Договор №45 от 12.03.2026',
      );
    });
  });

  group('OCR 2.0 (OcrOptions, Batch WinRT, FieldParser & AI Vision/Enhance)', () {
    test('OcrOptions persists autoRotate90 round-trip', () {
      const opts = OcrOptions(autoRotate90: false);
      final decoded = OcrOptions.fromJson(opts.toJson());
      expect(decoded.autoRotate90, isFalse);
      expect(OcrOptions.fromJson(const {}).autoRotate90, isTrue);
    });

    test('WindowsOcrBridge.recognizeBatch invokes batch script once and decodes JSON array', () async {
      final root = Directory.systemTemp.createTempSync('docradar_winbatch_');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final f1 = File('${root.path}/p1.jpg')..writeAsBytesSync([1, 2, 3]);
      final f2 = File('${root.path}/p2.jpg')..writeAsBytesSync([4, 5, 6]);
      var calls = 0;
      final bridge = WindowsOcrBridge(
        runProcess: (exe, args, env) async {
          calls++;
          final out = File(env['DOCRADAR_OCR_OUT']!);
          out.writeAsStringSync(
            jsonEncode([
              {'index': 0, 'text': 'Страница 1 текст'},
              {'index': 1, 'text': 'Страница 2 текст'},
            ]),
          );
          return ProcessResult(123, 0, '', '');
        },
      );
      final texts = await bridge.recognizeBatch([f1, f2]);
      expect(calls, 1);
      expect(texts, ['Страница 1 текст', 'Страница 2 текст']);
    });

    test('OcrFieldParser recognizes new RU templates and emits fieldConfidence', () {
      final parser = OcrFieldParser();
      final upd = parser.parse(
        'УНИВЕРСАЛЬНЫЙ ПЕРЕДАТОЧНЫЙ ДОКУМЕНТ № 123 от 10.01.2026\nИНН 7707083893\nСумма: 15000 руб.',
      );
      expect(upd.suggestedTemplateId, 'tpl_upd');
      expect(upd.fieldConfidence, isNotEmpty);

      final pay = parser.parse('ПЛАТЕЖНОЕ ПОРУЧЕНИЕ № 44 от 15.02.2026');
      expect(pay.suggestedTemplateId, 'tpl_payment_order');

      final order = parser.parse('ПРИКАЗ № 7-к от 01.03.2026\nО назначении ответственного');
      expect(order.suggestedTemplateId, 'tpl_order');

      final dms = parser.parse('ПОЛИС ДМС № 556677\nСрок действия до 31.12.2027');
      expect(dms.suggestedTemplateId, 'tpl_medical');
    });

    test('AiDocumentRouter enhanceOcrWithAi and recognizeImageWithVisionAi work via mocked Ollama', () async {
      final router = AiDocumentRouter(
        httpPost: (uri, headers, body, timeout) async {
          final decoded = jsonDecode(body) as Map;
          final msg = (decoded['messages'] as List).last as Map;
          if (msg.containsKey('images')) {
            return (
              status: 200,
              body: jsonEncode({
                'message': {'content': 'Распознанный текст с Vision-модели'},
              }),
            );
          }
          return (
            status: 200,
            body: jsonEncode({
              'message': {
                'content': jsonEncode({
                  'cleaned_text': 'ООО «Вектор» — договор №10',
                  'summary': 'Договор поставки оборудования.',
                  'fields': {'subject': 'Поставка оборудования'},
                }),
              },
            }),
          );
        },
      );
      const cfg = AiRoutingConfig(
        mode: 'local',
        localPreset: 'ollama',
        baseUrl: 'http://127.0.0.1:11434',
        model: 'qwen2.5:7b',
      );
      final enhanced = await router.enhanceOcrWithAi(
        config: cfg,
        ocrText: '000 «Вектор» — договор №10',
        title: 'Договор',
      );
      expect(enhanced?.cleanedText, 'ООО «Вектор» — договор №10');
      expect(enhanced?.summary, 'Договор поставки оборудования.');
      expect(enhanced?.fields['subject'], 'Поставка оборудования');

      final vision = await router.recognizeImageWithVisionAi(
        config: cfg,
        imageBytes: Uint8List.fromList([1, 2, 3, 4]),
        visionModel: 'qwen2.5vl:7b',
      );
      expect(vision, 'Распознанный текст с Vision-модели');
    });
  });
}
