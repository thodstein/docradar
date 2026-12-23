import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/ui/screens/scanner_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/widget_harness.dart';

/// A bright trapezoid sheet with text bands on a dark surface, suitable for
/// automatic document-quad detection.
Uint8List _photoPng({int width = 480, int height = 640}) {
  final canvas = img.Image(width: width, height: height);
  img.fill(canvas, color: img.ColorRgb8(48, 52, 60));
  const corners = [(0.18, 0.12), (0.80, 0.10), (0.92, 0.88), (0.08, 0.88)];
  final polygon = corners
      .map((c) => (x: c.$1 * (width - 1), y: c.$2 * (height - 1)))
      .toList();
  bool inside(double x, double y) {
    var sign = 0;
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final b = polygon[(i + 1) % polygon.length];
      final cross = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
      final s = cross > 0 ? 1 : (cross < 0 ? -1 : 0);
      if (s == 0) continue;
      if (sign == 0) {
        sign = s;
      } else if (s != sign) {
        return false;
      }
    }
    return true;
  }

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (!inside(x.toDouble(), y.toDouble())) continue;
      var v = 238 - (y / height * 12).round();
      final relY = y / height;
      for (final band in const [0.28, 0.36, 0.44, 0.52, 0.60, 0.68, 0.76]) {
        if ((relY - band).abs() < 0.012 &&
            x > width * 0.22 &&
            x < width * 0.76) {
          v = 40;
        }
      }
      canvas.setPixelRgb(x, y, v, v, v);
    }
  }
  return Uint8List.fromList(img.encodePng(canvas));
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

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_perspective_widget_');
  });

  tearDown(() async {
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

  testWidgets('scanner page menu opens perspective dialog and applies quad', (
    tester,
  ) async {
    final controller = (await tester.runAsync(() async {
      final c = newTestController(root);
      await c.init();
      return c;
    }))!;
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(960, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AppScope(
        controller: controller,
        child: MaterialApp(
          theme: DocRadarTheme.light(),
          home: Scaffold(body: ScannerScreen(initialImages: [_photoPng()])),
        ),
      ),
    );
    await tester.pump();
    await _waitFor(
      tester,
      () => find.textContaining('Страницы скана (1)').evaluate().isNotEmpty,
    );
    expect(find.byIcon(Icons.more_vert_rounded), findsWidgets);
    await tester.ensureVisible(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выровнять перспективу'));
    await tester.pump();
    await _waitFor(
      tester,
      () => find.text('Выравнивание перспективы').evaluate().isNotEmpty,
    );
    expect(find.byKey(const ValueKey('perspective-canvas')), findsOneWidget);
    // Automatic detection recognises the trapezoid and offers restoring it.
    expect(find.text('По автоопределению'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Dragging one corner must not throw or overflow.
    final canvas = find.byKey(const ValueKey('perspective-canvas'));
    final box = tester.getRect(canvas);
    await tester.dragFrom(box.center, const Offset(12, 8));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Применить'));
    await _waitFor(
      tester,
      () => find.textContaining('Перспектива выровнена').evaluate().isNotEmpty,
    );
    expect(find.text('Выравнивание перспективы'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('perspective dialog cancel leaves pages untouched', (
    tester,
  ) async {
    final controller = (await tester.runAsync(() async {
      final c = newTestController(root);
      await c.init();
      return c;
    }))!;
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
          home: Scaffold(body: ScannerScreen(initialImages: [_photoPng()])),
        ),
      ),
    );
    await tester.pump();
    await _waitFor(
      tester,
      () => find.textContaining('Страницы скана (1)').evaluate().isNotEmpty,
    );
    await tester.ensureVisible(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выровнять перспективу'));
    await tester.pump();
    await _waitFor(
      tester,
      () => find.text('Выравнивание перспективы').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(find.text('Выравнивание перспективы'), findsNothing);
    expect(find.textContaining('Перспектива выровнена'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
