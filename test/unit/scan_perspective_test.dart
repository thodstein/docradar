import 'dart:typed_data';

import 'package:docradar/core/ocr/scan_filters.dart';
import 'package:docradar/services/document_scanner_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Paints a bright perspective-distorted paper sheet with dark text lines on
/// a darker background.
Uint8List _syntheticPhoto({
  required List<ScanPoint> corners,
  int width = 600,
  int height = 800,
}) {
  final canvas = img.Image(width: width, height: height);
  img.fill(canvas, color: img.ColorRgb8(52, 56, 64));
  final polygon = corners
      .map((p) => (x: p.x * (width - 1), y: p.y * (height - 1)))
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
      // Paper with subtle shading, plus dark text-like horizontal bands.
      final shade = 236 - ((y / height) * 18).round();
      var v = shade;
      final relY = y / height;
      for (final band in const [
        0.24,
        0.31,
        0.38,
        0.45,
        0.52,
        0.59,
        0.66,
        0.73,
      ]) {
        if ((relY - band).abs() < 0.012 &&
            x > width * 0.2 &&
            x < width * 0.78) {
          v = 35;
        }
      }
      canvas.setPixelRgb(x, y, v, v, v);
    }
  }
  return Uint8List.fromList(img.encodePng(canvas));
}

void main() {
  group('ScanQuad', () {
    test(
      'full quadrilateral is detected, clamping, rotation and JSON round-trip',
      () {
        expect(ScanQuad.full.isFull, isTrue);
        expect(ScanQuad.full.area, 1.0);
        expect(ScanQuad.full.isValid, isTrue);

        const skew = ScanQuad(
          topLeft: ScanPoint(0.10, 0.12),
          topRight: ScanPoint(0.88, 0.16),
          bottomRight: ScanPoint(0.94, 0.88),
          bottomLeft: ScanPoint(0.06, 0.82),
        );
        expect(skew.isFull, isFalse);
        expect(skew.isValid, isTrue);
        expect(skew.area, closeTo(0.59, 0.04));

        final outOfBounds = const ScanQuad(
          topLeft: ScanPoint(-0.2, -0.1),
          topRight: ScanPoint(1.3, 0.0),
          bottomRight: ScanPoint(1.0, 1.0),
          bottomLeft: ScanPoint(0.0, 1.0),
        ).clamped();
        expect(outOfBounds.topLeft, const ScanPoint(0, 0));
        expect(outOfBounds.topRight, const ScanPoint(1, 0));

        final back = skew.rotatedCw().rotatedCcw();
        for (var i = 0; i < 4; i++) {
          expect((back.points[i].x - skew.points[i].x).abs(), lessThan(1e-6));
          expect((back.points[i].y - skew.points[i].y).abs(), lessThan(1e-6));
        }
        // Clockwise rotation maps old bottom-left to new top-left.
        final rot = skew.rotatedCw();
        expect(rot.topLeft.x, closeTo(1 - skew.bottomLeft.y, 1e-6));
        expect(rot.topLeft.y, closeTo(skew.bottomLeft.x, 1e-6));

        final json = skew.toJson();
        expect(ScanQuad.fromJson(json), skew);
        expect(ScanQuad.fromNormalizedList(skew.toNormalizedList()), skew);
        expect(ScanQuad.fromNormalizedList(const [1, 2, 3]), ScanQuad.full);

        final selfIntersecting = ScanQuad(
          topLeft: ScanPoint(0.1, 0.1),
          topRight: ScanPoint(0.9, 0.9),
          bottomRight: ScanPoint(0.9, 0.1),
          bottomLeft: ScanPoint(0.1, 0.9),
        );
        expect(selfIntersecting.isValid, isFalse);
        const counterClockwise = ScanQuad(
          topLeft: ScanPoint(0, 0),
          topRight: ScanPoint(0, 1),
          bottomRight: ScanPoint(1, 1),
          bottomLeft: ScanPoint(1, 0),
        );
        expect(counterClockwise.isValid, isFalse);
      },
    );
  });

  group('Perspective detection and rectification', () {
    const corners = [
      ScanPoint(0.20, 0.14), // top-left
      ScanPoint(0.78, 0.10), // top-right
      ScanPoint(0.92, 0.86), // bottom-right
      ScanPoint(0.08, 0.90), // bottom-left
    ];

    test('detects a trapezoidal paper sheet on a dark surface', () {
      final bytes = _syntheticPhoto(corners: corners);
      final decoded = img.decodePng(bytes)!;
      final quad = ScanFilters.detectDocumentQuad(decoded);
      expect(quad, isNotNull, reason: 'document quad should be detected');
      final expected = ScanQuad.fromPoints(corners);
      final got = quad!;
      for (var i = 0; i < 4; i++) {
        expect(
          (got.points[i].x - expected.points[i].x).abs(),
          lessThan(0.07),
          reason: 'corner $i x: $got vs $expected',
        );
        expect(
          (got.points[i].y - expected.points[i].y).abs(),
          lessThan(0.07),
          reason: 'corner $i y: $got vs $expected',
        );
      }
    });

    test('rectifies keystone photo and removes dark background', () {
      final bytes = _syntheticPhoto(corners: corners);
      final decoded = img.decodePng(bytes)!;
      final quad = ScanQuad.fromPoints(corners);
      final rectified = ScanFilters.rectifyPerspective(decoded, quad);
      expect(rectified.width, greaterThan(300));
      expect(rectified.height, greaterThan(450));
      // After rectification almost the entire frame is bright paper (with a
      // few dark text lines) and no dark background corners remain.
      var bright = 0;
      var total = 0;
      var lumSum = 0.0;
      for (var y = 0; y < rectified.height; y += 3) {
        for (var x = 0; x < rectified.width; x += 3) {
          final p = rectified.getPixel(x, y);
          total++;
          lumSum += p.r.toDouble();
          if (p.r > 160 && p.g > 160 && p.b > 160) bright++;
        }
      }
      expect(bright / total, greaterThan(0.70));
      expect(lumSum / total, greaterThan(165));
      for (final corner in [
        (2, 2),
        (rectified.width - 3, 2),
        (2, rectified.height - 3),
        (rectified.width - 3, rectified.height - 3),
      ]) {
        final p = rectified.getPixel(corner.$1, corner.$2);
        expect(p.r, greaterThan(175), reason: 'corner $corner must be paper');
      }
      // Full or invalid quads are passed through unchanged.
      expect(
        identical(
          ScanFilters.rectifyPerspective(decoded, ScanQuad.full),
          decoded,
        ),
        isTrue,
      );
    });

    test('uses projective mapping, not bilinear rectification', () {
      const corners = [
        ScanPoint(0.18, 0.10),
        ScanPoint(0.82, 0.14),
        ScanPoint(0.95, 0.90),
        ScanPoint(0.05, 0.82),
      ];
      const w = 240;
      const h = 240;
      (double, double) px(ScanPoint p) => (p.x * (w - 1), p.y * (h - 1));
      final tl = px(corners[0]);
      final tr = px(corners[1]);
      final br = px(corners[2]);
      final bl = px(corners[3]);
      // Diagonal intersection (projective center) differs from the arithmetic
      // mean of corners on a perspective quad.
      (double, double) intersect(
        (double, double) a,
        (double, double) b,
        (double, double) c,
        (double, double) d,
      ) {
        final x1 = a.$1, y1 = a.$2, x2 = b.$1, y2 = b.$2;
        final x3 = c.$1, y3 = c.$2, x4 = d.$1, y4 = d.$2;
        final den = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4);
        final t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / den;
        return (x1 + t * (x2 - x1), y1 + t * (y2 - y1));
      }

      final center = intersect(tl, br, tr, bl);
      final source = img.Image(width: w, height: h);
      img.fill(source, color: img.ColorRgb8(255, 255, 255));
      img.fillCircle(
        source,
        x: center.$1.round(),
        y: center.$2.round(),
        radius: 5,
        color: img.ColorRgb8(0, 0, 0),
      );
      final out = ScanFilters.rectifyPerspective(
        source,
        ScanQuad.fromPoints(corners),
      );
      final mid = out.getPixel(out.width ~/ 2, out.height ~/ 2);
      expect(
        mid.r,
        lessThan(120),
        reason: 'output center must sample the quad diagonal intersection',
      );
      expect(out.getPixel(2, 2).r, greaterThan(240));
    });

    test('returns null for plain white or flat images', () {
      final white = img.Image(width: 400, height: 500);
      img.fill(white, color: img.ColorRgb8(248, 248, 248));
      expect(ScanFilters.detectDocumentQuad(white), isNull);
      final flat = img.Image(width: 400, height: 500);
      img.fill(flat, color: img.ColorRgb8(90, 90, 90));
      expect(ScanFilters.detectDocumentQuad(flat), isNull);
      final small = img.Image(width: 60, height: 60);
      expect(ScanFilters.detectDocumentQuad(small), isNull);
    });

    test(
      'DocumentScannerService applies perspective in the render pipeline',
      () async {
        final service = DocumentScannerService();
        final bytes = _syntheticPhoto(corners: corners);
        final quad = await service.detectPerspective(bytes);
        expect(quad, isNotNull);
        final prepared = await service.preparePage(
          bytes,
          options: const ScanPageOptions(
            filter: ScanFilterMode.original,
            autoCrop: false,
            autoStraighten: false,
          ),
        );
        expect(prepared.original.width, 600);
        final rendered = await service.renderPage(
          prepared.original.bytes,
          options: ScanPageOptions(
            filter: ScanFilterMode.original,
            autoCrop: false,
            autoStraighten: false,
            perspective: quad,
          ),
        );
        expect(rendered.width, lessThan(prepared.original.width));
        expect(rendered.width, greaterThan(300));
        // Re-rendering without perspective is non-destructive and unchanged.
        final plain = await service.renderPage(
          prepared.original.bytes,
          options: const ScanPageOptions(
            filter: ScanFilterMode.original,
            autoCrop: false,
            autoStraighten: false,
          ),
        );
        expect(plain.width, prepared.original.width);
        expect(plain.height, prepared.original.height);
        expect(plain.bytes, isNot(rendered.bytes));
      },
    );

    test('rotating options rotates the persisted perspective quad', () {
      const options = ScanPageOptions(
        filter: ScanFilterMode.original,
        perspective: ScanQuad(
          topLeft: ScanPoint(0.15, 0.10),
          topRight: ScanPoint(0.85, 0.12),
          bottomRight: ScanPoint(0.90, 0.90),
          bottomLeft: ScanPoint(0.10, 0.88),
        ),
      );
      final rotated = options.copyWith(
        quarterTurns: 1,
        perspective: options.perspective!.rotatedCw(),
      );
      expect(rotated.quarterTurns, 1);
      expect(rotated.perspective, options.perspective!.rotatedCw());
      final cleared = rotated.copyWith(clearPerspective: true);
      expect(cleared.perspective, isNull);
    });
  });

  test('synthetic test fixture has both dark background and light paper', () {
    final imgData = img.decodePng(
      _syntheticPhoto(
        corners: const [
          ScanPoint(0.2, 0.2),
          ScanPoint(0.8, 0.2),
          ScanPoint(0.8, 0.8),
          ScanPoint(0.2, 0.8),
        ],
      ),
    )!;
    final corner = imgData.getPixel(1, 1);
    final center = imgData.getPixel(imgData.width ~/ 2, imgData.height ~/ 2);
    expect(corner.r, lessThan(100));
    expect(center.r, greaterThan(150));
  });
}
