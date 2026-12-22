import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/ui/screens/scanner_screen.dart';
import 'package:docradar/ui/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/widget_harness.dart';

Uint8List _colorPng({int width = 180, int height = 120}) {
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
  return Uint8List.fromList(img.encodePng(im));
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int rounds = 350,
}) async {
  for (var i = 0; i < rounds && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(condition(), isTrue, reason: 'UI condition was not reached in time');
}

Future<AppController> _makeController(
  WidgetTester tester,
  Directory root,
) async {
  final controller = await tester.runAsync(() async {
    final c = newTestController(root);
    await c.init();
    return c;
  });
  return controller!;
}

Future<void> _pumpScanner(
  WidgetTester tester,
  AppController controller, {
  List<Uint8List>? initialImages,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(
        theme: DocRadarTheme.light(),
        home: Scaffold(body: ScannerScreen(initialImages: initialImages)),
      ),
    ),
  );
  await tester.pump();
}

Uint8List _pagePreviewBytes(WidgetTester tester, int index) {
  final image = tester.widget<Image>(
    find.byKey(ValueKey('scan-page-image-$index')),
  );
  final provider = image.image as MemoryImage;
  return provider.bytes;
}

bool _hasRedPixels(Uint8List jpeg) {
  final im = img.decodeImage(jpeg)!;
  for (final px in im) {
    if (px.r > px.g + 55 && px.r > px.b + 55) return true;
  }
  return false;
}

void main() {
  late Directory root;

  setUp(() {
    EditableText.debugDeterministicCursor = true;
    root = Directory.systemTemp.createTempSync('docradar_scanner_widget_');
  });

  tearDown(() async {
    EditableText.debugDeterministicCursor = false;
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        if (!root.existsSync()) return;
        root.deleteSync(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
  });

  testWidgets(
    'scanner renders pages without overflow on 320 and 390 px screens',
    (tester) async {
      final controller = await _makeController(tester, root);
      addTearDown(controller.dispose);

      for (final size in const [Size(320, 640), Size(390, 844)]) {
        await _pumpScanner(
          tester,
          controller,
          initialImages: [_colorPng(), _colorPng(width: 120, height: 160)],
          size: size,
        );
        await _waitFor(
          tester,
          () => find.textContaining('Страницы скана (2)').evaluate().isNotEmpty,
        );
        expect(tester.takeException(), isNull, reason: 'overflow at $size');
        expect(find.text('Сканер документов'), findsOneWidget);
        expect(find.byKey(const ValueKey('scan-filter-bw')), findsOneWidget);
        expect(find.byKey(const ValueKey('scan-autocrop')), findsOneWidget);
        expect(find.byKey(const ValueKey('scan-dest-inbox')), findsOneWidget);
        // Scroll to the save section to ensure the whole list lays out.
        final saveButton = find.textContaining('Сохранить PDF');
        await tester.ensureVisible(saveButton);
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow after scroll $size',
        );
      }
    },
  );

  testWidgets(
    'changing the filter re-renders from the original (color returns)',
    (tester) async {
      final controller = await _makeController(tester, root);
      addTearDown(controller.dispose);
      await _pumpScanner(tester, controller, initialImages: [_colorPng()]);
      await _waitFor(
        tester,
        () => find.textContaining('Страницы скана (1)').evaluate().isNotEmpty,
      );
      final bwPreview = _pagePreviewBytes(tester, 0);
      expect(_hasRedPixels(bwPreview), isFalse);
      final bwImage = img.decodeImage(bwPreview)!;
      for (final px in bwImage) {
        expect((px.r - px.g).abs(), lessThanOrEqualTo(10));
        expect((px.g - px.b).abs(), lessThanOrEqualTo(10));
      }

      final colorChip = find.byKey(const ValueKey('scan-filter-color'));
      await tester.ensureVisible(colorChip);
      await tester.pump();
      await tester.tap(colorChip);
      await _waitFor(
        tester,
        () => find
            .textContaining('Фильтр «Цветной документ» применён')
            .evaluate()
            .isNotEmpty,
      );
      final colorPreview = _pagePreviewBytes(tester, 0);
      expect(_hasRedPixels(colorPreview), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('deleting a page can be undone and crop dialog applies a crop', (
    tester,
  ) async {
    final controller = await _makeController(tester, root);
    addTearDown(controller.dispose);
    await _pumpScanner(
      tester,
      controller,
      initialImages: [_colorPng(), _colorPng()],
    );
    await _waitFor(
      tester,
      () => find.textContaining('Страницы скана (2)').evaluate().isNotEmpty,
    );

    final menu = find.byTooltip('Действия со страницей');
    expect(menu, findsNWidgets(2));
    await tester.ensureVisible(menu.first);
    await tester.pumpAndSettle();
    await tester.tap(menu.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить страницу'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Страницы скана (1)'), findsOneWidget);

    final undo = find.text('Вернуть страницу');
    await tester.ensureVisible(undo);
    await tester.pumpAndSettle();
    await tester.tap(undo);
    await tester.pump();
    expect(find.textContaining('Страницы скана (2)'), findsOneWidget);

    // Open crop dialog on the first page.
    await tester.ensureVisible(find.byTooltip('Действия со страницей').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Действия со страницей').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Кадрировать'));
    await _waitFor(
      tester,
      () => find.text('Кадрирование страницы').evaluate().isNotEmpty,
    );
    final canvas = find.byKey(const ValueKey('crop-canvas'));
    expect(canvas, findsOneWidget);
    final topLeft = tester.getTopLeft(canvas);
    await tester.dragFrom(topLeft + const Offset(4, 4), const Offset(50, 40));
    await tester.pump();
    await tester.tap(find.text('Применить'));
    await _waitFor(
      tester,
      () => find.textContaining('Кадрирование применено').evaluate().isNotEmpty,
    );
    final croppedPreview = img.decodeImage(_pagePreviewBytes(tester, 0))!;
    expect(croppedPreview.width, lessThan(180));
    expect(croppedPreview.height, lessThan(120));
    expect(tester.takeException(), isNull);
  });

  testWidgets('OCR settings fit a 390px screen and persist choices', (
    tester,
  ) async {
    final controller = await _makeController(tester, root);
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AppScope(
        controller: controller,
        child: MaterialApp(
          theme: DocRadarTheme.light(),
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await idle(tester, rounds: 10);
    expect(tester.takeException(), isNull);

    final language = find.byKey(const ValueKey('ocr-lang-eng'));
    await tester.ensureVisible(language);
    await tester.pump();
    await tester.tap(language);
    await _waitFor(tester, () => controller.settings.ocrLanguage == 'eng');

    final psm = find.byKey(const ValueKey('ocr-psm-11'));
    await tester.ensureVisible(psm);
    await tester.pump();
    await tester.tap(psm);
    await _waitFor(tester, () => controller.settings.ocrPsm == 11);

    final preprocess = find.byKey(const ValueKey('ocr-preprocess-document'));
    await tester.ensureVisible(preprocess);
    await tester.pump();
    await tester.tap(preprocess);
    await _waitFor(
      tester,
      () => controller.settings.ocrPreprocess == 'document',
    );

    final scanColor = find.byKey(const ValueKey('scan-default-color'));
    await tester.ensureVisible(scanColor);
    await tester.pump();
    await tester.tap(scanColor);
    await _waitFor(
      tester,
      () => controller.settings.scanDefaultFilter == 'color',
    );
    bool chipSelected(String key) {
      final f = find.byKey(ValueKey(key));
      return f.evaluate().isNotEmpty && tester.widget<ChoiceChip>(f).selected;
    }

    // Let the serialized settings writes complete and rebuild the UI; the
    // tmp file disappears only after the final rename.
    final tmpFile = File('${controller.settingsFile.path}.tmp');
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      final saved =
          !controller.settingsWritesPending &&
          controller.settingsFile.existsSync() &&
          !tmpFile.existsSync() &&
          controller.settingsFile.readAsStringSync().contains(
            '"scan_default_filter": "color"',
          );
      if (saved &&
          chipSelected('ocr-lang-eng') &&
          chipSelected('scan-default-color')) {
        break;
      }
    }
    expect(controller.settingsWritesPending, isFalse);
    expect(chipSelected('ocr-lang-eng'), isTrue);
    expect(chipSelected('scan-default-color'), isTrue);
    expect(tmpFile.existsSync(), isFalse);
    // Verify the narrower 320 px layout builds without overflow.
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    await idle(tester, rounds: 4);
    expect(tester.takeException(), isNull);
  });
}
