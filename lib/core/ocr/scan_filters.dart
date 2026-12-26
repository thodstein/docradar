import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Visual presets available in the built-in document scanner.
enum ScanFilterMode { bw, stamps, gray, color, original }

extension ScanFilterModeX on ScanFilterMode {
  String get labelRu => switch (this) {
    ScanFilterMode.bw => 'Ч/Б документ',
    ScanFilterMode.stamps => 'Документ + печати',
    ScanFilterMode.gray => 'Серый документ',
    ScanFilterMode.color => 'Цветной документ',
    ScanFilterMode.original => 'Оригинал',
  };

  String get shortLabelRu => switch (this) {
    ScanFilterMode.bw => 'Ч/Б',
    ScanFilterMode.stamps => 'Печати',
    ScanFilterMode.gray => 'Серый',
    ScanFilterMode.color => 'Цвет',
    ScanFilterMode.original => 'Оригинал',
  };

  String get descriptionRu => switch (this) {
    ScanFilterMode.bw =>
      'Адаптивное чёрно-белое усиление: ровный белый фон даже при тенях',
    ScanFilterMode.stamps =>
      'Белый фон и чёткий чёрный текст с сохранением синих и красных печатей и подписей',
    ScanFilterMode.gray =>
      'Оттенки серого с выравниванием контраста и лёгкой резкостью',
    ScanFilterMode.color =>
      'Цветной документ: баланс белого, контраст и резкость',
    ScanFilterMode.original => 'Без цветового фильтра: естественные цвета, ориентация EXIF и уменьшение огромных фото (геометрия — по переключателям)',
  };

  static ScanFilterMode parse(String? raw) {
    for (final m in ScanFilterMode.values) {
      if (m.name == raw) return m;
    }
    return ScanFilterMode.bw;
  }
}

/// Options controlling the offline scan page pipeline.
class ScanProcessOptions {
  const ScanProcessOptions({
    this.filter = ScanFilterMode.bw,
    this.autoCrop = true,
    this.autoStraighten = true,
    this.maxDimension = ScanFilters.defaultMaxDimension,
    this.jpegQuality = 90,
  });

  final ScanFilterMode filter;
  final bool autoCrop;
  final bool autoStraighten;
  final int maxDimension;
  final int jpegQuality;

  ScanProcessOptions copyWith({
    ScanFilterMode? filter,
    bool? autoCrop,
    bool? autoStraighten,
    int? maxDimension,
    int? jpegQuality,
  }) => ScanProcessOptions(
    filter: filter ?? this.filter,
    autoCrop: autoCrop ?? this.autoCrop,
    autoStraighten: autoStraighten ?? this.autoStraighten,
    maxDimension: maxDimension ?? this.maxDimension,
    jpegQuality: jpegQuality ?? this.jpegQuality,
  );
}

/// Normalized crop rectangle (values in 0..1) applied to a scan page.
class ScanCrop {
  const ScanCrop({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  static const ScanCrop full = ScanCrop(left: 0, top: 0, width: 1, height: 1);

  static const double minSize = 0.04;

  bool get isFull =>
      left <= 0.001 && top <= 0.001 && width >= 0.999 && height >= 0.999;

  ScanCrop clamped() {
    var l = left.clamp(0.0, 1.0);
    var t = top.clamp(0.0, 1.0);
    var w = width.clamp(minSize, 1.0);
    var h = height.clamp(minSize, 1.0);
    if (l + w > 1.0) l = (1.0 - w).clamp(0.0, 1.0);
    if (t + h > 1.0) t = (1.0 - h).clamp(0.0, 1.0);
    return ScanCrop(left: l, top: t, width: w, height: h);
  }

  /// Transforms the crop alongside a 90° clockwise page rotation.
  ScanCrop rotatedCw() {
    final c = clamped();
    return ScanCrop(
      left: 1.0 - (c.top + c.height),
      top: c.left,
      width: c.height,
      height: c.width,
    ).clamped();
  }

  /// Transforms the crop alongside a 90° counter-clockwise rotation.
  ScanCrop rotatedCcw() {
    final c = clamped();
    return ScanCrop(
      left: c.top,
      top: 1.0 - (c.left + c.width),
      width: c.height,
      height: c.width,
    ).clamped();
  }

  Map<String, dynamic> toJson() => {
    'left': left,
    'top': top,
    'width': width,
    'height': height,
  };

  factory ScanCrop.fromJson(Map<String, dynamic> json) => ScanCrop(
    left: (json['left'] as num?)?.toDouble() ?? 0,
    top: (json['top'] as num?)?.toDouble() ?? 0,
    width: (json['width'] as num?)?.toDouble() ?? 1,
    height: (json['height'] as num?)?.toDouble() ?? 1,
  ).clamped();

  @override
  bool operator ==(Object other) =>
      other is ScanCrop &&
      (other.left - left).abs() < 1e-6 &&
      (other.top - top).abs() < 1e-6 &&
      (other.width - width).abs() < 1e-6 &&
      (other.height - height).abs() < 1e-6;

  @override
  int get hashCode => Object.hash(
    (left * 10000).round(),
    (top * 10000).round(),
    (width * 10000).round(),
    (height * 10000).round(),
  );
}

/// A point in normalized page coordinates (0..1, origin top-left).
class ScanPoint {
  const ScanPoint(this.x, this.y);

  final double x;
  final double y;

  ScanPoint clamped() =>
      ScanPoint(x.clamp(0.0, 1.0).toDouble(), y.clamp(0.0, 1.0).toDouble());

  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  factory ScanPoint.fromJson(Map<String, dynamic> json) => ScanPoint(
    (json['x'] as num?)?.toDouble() ?? 0,
    (json['y'] as num?)?.toDouble() ?? 0,
  );

  @override
  bool operator ==(Object other) =>
      other is ScanPoint &&
      (other.x - x).abs() < 1e-6 &&
      (other.y - y).abs() < 1e-6;

  @override
  int get hashCode => Object.hash((x * 10000).round(), (y * 10000).round());

  @override
  String toString() => 'ScanPoint($x, $y)';
}

/// Four normalized corners of the document for perspective (keystone)
/// correction, ordered clockwise from the top-left corner.
class ScanQuad {
  const ScanQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  final ScanPoint topLeft;
  final ScanPoint topRight;
  final ScanPoint bottomRight;
  final ScanPoint bottomLeft;

  static const ScanQuad full = ScanQuad(
    topLeft: ScanPoint(0, 0),
    topRight: ScanPoint(1, 0),
    bottomRight: ScanPoint(1, 1),
    bottomLeft: ScanPoint(0, 1),
  );

  List<ScanPoint> get points => [topLeft, topRight, bottomRight, bottomLeft];

  factory ScanQuad.fromPoints(Iterable<ScanPoint> points) {
    final p = points.toList(growable: false);
    if (p.length != 4) return full;
    return ScanQuad(
      topLeft: p[0],
      topRight: p[1],
      bottomRight: p[2],
      bottomLeft: p[3],
    ).clamped();
  }

  factory ScanQuad.fromNormalizedList(List<double> values) {
    if (values.length != 8) return full;
    return ScanQuad(
      topLeft: ScanPoint(values[0], values[1]),
      topRight: ScanPoint(values[2], values[3]),
      bottomRight: ScanPoint(values[4], values[5]),
      bottomLeft: ScanPoint(values[6], values[7]),
    ).clamped();
  }

  List<double> toNormalizedList() => [
    topLeft.x,
    topLeft.y,
    topRight.x,
    topRight.y,
    bottomRight.x,
    bottomRight.y,
    bottomLeft.x,
    bottomLeft.y,
  ];

  bool get isFull =>
      (topLeft.x).abs() < 0.01 &&
      (topLeft.y).abs() < 0.01 &&
      (topRight.x - 1).abs() < 0.01 &&
      (topRight.y).abs() < 0.01 &&
      (bottomRight.x - 1).abs() < 0.01 &&
      (bottomRight.y - 1).abs() < 0.01 &&
      (bottomLeft.x).abs() < 0.01 &&
      (bottomLeft.y - 1).abs() < 0.01;

  ScanQuad clamped() => ScanQuad(
    topLeft: topLeft.clamped(),
    topRight: topRight.clamped(),
    bottomRight: bottomRight.clamped(),
    bottomLeft: bottomLeft.clamped(),
  );

  /// Signed polygon area in normalized units (full clockwise frame = 1.0).
  double get signedArea {
    final p = points;
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = p[i];
      final b = p[(i + 1) % 4];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum / 2;
  }

  /// Polygon area magnitude in normalized units (full frame = 1.0).
  double get area => signedArea.abs();

  /// Valid clockwise convex quadrilateral (TL→TR→BR→BL) with believable area.
  bool get isValid {
    if (signedArea < 0.02) return false;
    final p = points;
    for (var i = 0; i < 4; i++) {
      final a = p[i];
      final b = p[(i + 1) % 4];
      final c = p[(i + 2) % 4];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross <= 1e-6) return false;
    }
    return true;
  }

  /// Rotates the quad alongside a 90° clockwise page rotation.
  ScanQuad rotatedCw() {
    ScanPoint t(ScanPoint p) => ScanPoint(1 - p.y, p.x);
    return ScanQuad(
      topLeft: t(bottomLeft),
      topRight: t(topLeft),
      bottomRight: t(topRight),
      bottomLeft: t(bottomRight),
    ).clamped();
  }

  /// Rotates the quad alongside a 90° counter-clockwise page rotation.
  ScanQuad rotatedCcw() {
    ScanPoint t(ScanPoint p) => ScanPoint(p.y, 1 - p.x);
    return ScanQuad(
      topLeft: t(topRight),
      topRight: t(bottomRight),
      bottomRight: t(bottomLeft),
      bottomLeft: t(topLeft),
    ).clamped();
  }

  Map<String, dynamic> toJson() => {
    'top_left': topLeft.toJson(),
    'top_right': topRight.toJson(),
    'bottom_right': bottomRight.toJson(),
    'bottom_left': bottomLeft.toJson(),
  };

  factory ScanQuad.fromJson(Map<String, dynamic> json) {
    final tl = json['top_left'];
    final tr = json['top_right'];
    final br = json['bottom_right'];
    final bl = json['bottom_left'];
    if (tl is Map && tr is Map && br is Map && bl is Map) {
      return ScanQuad(
        topLeft: ScanPoint.fromJson(tl.cast<String, dynamic>()),
        topRight: ScanPoint.fromJson(tr.cast<String, dynamic>()),
        bottomRight: ScanPoint.fromJson(br.cast<String, dynamic>()),
        bottomLeft: ScanPoint.fromJson(bl.cast<String, dynamic>()),
      ).clamped();
    }
    return full;
  }

  @override
  bool operator ==(Object other) =>
      other is ScanQuad &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomRight == bottomRight &&
      other.bottomLeft == bottomLeft;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomRight, bottomLeft);

  @override
  String toString() =>
      'ScanQuad($topLeft, $topRight, $bottomRight, $bottomLeft)';
}

/// Pure-Dart offline image conditioning for the scanner and OCR pipeline.
///
/// All operations are deterministic (no network, no native OpenCV):
/// * EXIF orientation + size cap;
/// * document quad detection and projective (perspective) rectification;
/// * automatic white-margin crop after edge detection on a small preview;
/// * small-angle deskew by projection-profile variance;
/// * adaptive local threshold (integral image) for clean "Ч/Б документ" scans;
/// * contrast/sharpening enhancement for gray and colour documents.
class ScanFilters {
  ScanFilters._();

  /// ~300 dpi for an A4 page (2480×3508), matching Tesseract's recommended
  /// input resolution for OCR while still fitting comfortably in memory.
  static const int defaultMaxDimension = 3508;

  static img.Image? decodeNormalized(
    Uint8List bytes, {
    int maxDimension = defaultMaxDimension,
  }) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    return orientAndResize(decoded, maxDimension: maxDimension);
  }

  /// Applies EXIF orientation and downscales the largest side to [maxDimension].
  static img.Image orientAndResize(
    img.Image source, {
    int maxDimension = defaultMaxDimension,
  }) {
    var image = img.bakeOrientation(source);
    final cap = maxDimension < 320 ? 320 : maxDimension;
    final longest = math.max(image.width, image.height);
    if (longest > cap) {
      final ratio = cap / longest;
      image = img.copyResize(
        image,
        width: math.max(1, (image.width * ratio).round()),
        height: math.max(1, (image.height * ratio).round()),
        interpolation: img.Interpolation.average,
      );
    }
    return image;
  }

  /// Estimates the small baseline skew in degrees (positive = text slopes down
  /// to the right). Returns `0` for blank or tiny images.
  static double estimateSkewAngle(img.Image source) {
    if (source.width < 240 || source.height < 160) return 0;
    final preview = _resizeForPreview(source, 480);
    final w = preview.width;
    final h = preview.height;
    final gray = Uint8List(w * h);
    var minL = 255;
    var maxL = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = preview.getPixel(x, y);
        final lum = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round().clamp(
          0,
          255,
        );
        gray[y * w + x] = lum;
        if (lum < minL) minL = lum;
        if (lum > maxL) maxL = lum;
      }
    }
    if (maxL - minL < 24) return 0;
    final threshold = _otsuThreshold(gray);
    final dark = <int>[];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (gray[y * w + x] <= threshold) dark.add(y * w + x);
      }
    }
    // Too much "ink" means a photo/illustration rather than a document page.
    final ratio = dark.length / gray.length;
    if (dark.isEmpty || ratio > 0.55) return 0;

    double score(double degrees) {
      final slope = math.tan(degrees * math.pi / 180.0);
      final bins = <int, int>{};
      for (final idx in dark) {
        final y = idx ~/ w;
        final x = idx % w;
        final key = (y - slope * x).round();
        bins[key] = (bins[key] ?? 0) + 1;
      }
      var sum = 0.0;
      var sumSq = 0.0;
      for (final c in bins.values) {
        sum += c;
        sumSq += c * c;
      }
      final n = bins.length;
      if (n == 0) return 0;
      final mean = sum / n;
      return sumSq / n - mean * mean;
    }

    var bestAngle = 0.0;
    var bestScore = score(0);
    for (var angle = -8.0; angle <= 8.0; angle += 1.0) {
      if (angle == 0) continue;
      final s = score(angle);
      if (s > bestScore) {
        bestScore = s;
        bestAngle = angle;
      }
    }
    // Refine around the best integer angle with 0.25-degree steps (iterate
    // from the fixed base so updates do not shift subsequent sample points).
    final baseAngle = bestAngle;
    for (var offset = -0.75; offset <= 0.75; offset += 0.25) {
      final angle = baseAngle + offset;
      if (angle == baseAngle || angle < -8.0 || angle > 8.0) continue;
      final s = score(angle);
      if (s > bestScore) {
        bestScore = s;
        bestAngle = angle;
      }
    }
    return bestAngle.abs() < 0.6 ? 0 : bestAngle;
  }

  /// Rotates an image by [quarterTurns] × 90° clockwise on a white background.
  static img.Image rotate90(img.Image source, int quarterTurns) {
    final turns = ((quarterTurns % 4) + 4) % 4;
    if (turns == 0) return img.Image.from(source);
    final copy = img.Image.from(source);
    copy.backgroundColor = img.ColorRgb8(255, 255, 255);
    return img.copyRotate(copy, angle: turns * 90);
  }

  /// Crops an image using a normalized rectangle; returns [source] for a
  /// full-frame crop and clamps against rounding edges.
  static img.Image cropNormalized(img.Image source, ScanCrop? crop) {
    if (crop == null) return source;
    final c = crop.clamped();
    if (c.isFull) return source;
    final x0 = (c.left * source.width).floor().clamp(0, source.width - 1);
    final y0 = (c.top * source.height).floor().clamp(0, source.height - 1);
    final x1 = ((c.left + c.width) * source.width).ceil().clamp(
      x0 + 1,
      source.width,
    );
    final y1 = ((c.top + c.height) * source.height).ceil().clamp(
      y0 + 1,
      source.height,
    );
    return img.copyCrop(source, x: x0, y: y0, width: x1 - x0, height: y1 - y0);
  }

  /// Projects a quadrilateral [quad] (normalized corners) onto a full
  /// rectangular image, removing perspective keystone distortion. Returns
  /// [source] for full/implausible quads or tiny images.
  static img.Image rectifyPerspective(
    img.Image source,
    ScanQuad quad, {
    int maxDimension = defaultMaxDimension,
  }) {
    if (source.width < 2 || source.height < 2) return source;
    // Clamp coordinates and validate ordering when rendering.
    final q = quad.clamped();
    if (q.isFull || !q.isValid) return source;
    // True projective (homography) warp from the unit square to the quad,
    // working in normalized source coordinates. `image.copyRectify` is only
    // bilinear and keeps straight perspective edges bent, so it is not used.
    final x0 = q.topLeft.x.toDouble();
    final y0 = q.topLeft.y.toDouble();
    final x1 = q.topRight.x.toDouble();
    final y1 = q.topRight.y.toDouble();
    final x2 = q.bottomRight.x.toDouble();
    final y2 = q.bottomRight.y.toDouble();
    final x3 = q.bottomLeft.x.toDouble();
    final y3 = q.bottomLeft.y.toDouble();
    final dx1 = x1 - x2;
    final dx2 = x3 - x2;
    final dx3 = x0 - x1 + x2 - x3;
    final dy1 = y1 - y2;
    final dy2 = y3 - y2;
    final dy3 = y0 - y1 + y2 - y3;
    double a13 = 0;
    double a23 = 0;
    if (dx3.abs() > 1e-9 || dy3.abs() > 1e-9) {
      final den = dx1 * dy2 - dx2 * dy1;
      if (den.abs() < 1e-9) return source;
      a13 = (dx3 * dy2 - dx2 * dy3) / den;
      a23 = (dx1 * dy3 - dx3 * dy1) / den;
    }
    final a11 = x1 - x0 + a13 * x1;
    final a21 = x3 - x0 + a23 * x3;
    final a31 = x0;
    final a12 = y1 - y0 + a13 * y1;
    final a22 = y3 - y0 + a23 * y3;
    final a32 = y0;

    // Estimate a natural output aspect ratio from opposite edge lengths.
    double edge(double ax, double ay, double bx, double by) {
      final dx = (bx - ax) * (source.width - 1);
      final dy = (by - ay) * (source.height - 1);
      return math.sqrt(dx * dx + dy * dy);
    }

    var outW = ((edge(x0, y0, x1, y1) + edge(x3, y3, x2, y2)) / 2).round();
    var outH = ((edge(x0, y0, x3, y3) + edge(x1, y1, x2, y2)) / 2).round();
    if (outW < 16 || outH < 16) return source;
    final cap = maxDimension < 320 ? 320 : maxDimension;
    final longest = math.max(outW, outH);
    if (longest > cap) {
      final ratio = cap / longest;
      outW = math.max(16, (outW * ratio).round());
      outH = math.max(16, (outH * ratio).round());
    }

    final sw = source.width;
    final sh = source.height;
    final srcBytes = source.getBytes(order: img.ChannelOrder.rgba);
    final outBytes = Uint8List(outW * outH * 3);
    final maxX = (sw - 1).toDouble();
    final maxY = (sh - 1).toDouble();
    final outDenX = outW > 1 ? (outW - 1).toDouble() : 1.0;
    final outDenY = outH > 1 ? (outH - 1).toDouble() : 1.0;
    var o = 0;
    for (var y = 0; y < outH; y++) {
      final v = y / outDenY;
      final numVx = a21 * v + a31;
      final numVy = a22 * v + a32;
      final denV = a23 * v + 1.0;
      for (var x = 0; x < outW; x++) {
        final u = x / outDenX;
        final den = a13 * u + denV;
        final sxN = (a11 * u + numVx) / den;
        final syN = (a12 * u + numVy) / den;
        if (!sxN.isFinite || !syN.isFinite) {
          outBytes[o++] = 255;
          outBytes[o++] = 255;
          outBytes[o++] = 255;
          continue;
        }
        final sx = sxN * maxX;
        final sy = syN * maxY;
        if (sx < -0.5 || sy < -0.5 || sx > maxX + 0.5 || sy > maxY + 0.5) {
          outBytes[o++] = 255;
          outBytes[o++] = 255;
          outBytes[o++] = 255;
          continue;
        }
        final cx = sx.clamp(0.0, maxX);
        final cy = sy.clamp(0.0, maxY);
        final ix = cx.floor();
        final iy = cy.floor();
        final ix1 = ix + 1 < sw ? ix + 1 : sw - 1;
        final iy1 = iy + 1 < sh ? iy + 1 : sh - 1;
        final fx = cx - ix;
        final fy = cy - iy;
        final i00 = (iy * sw + ix) * 4;
        final i10 = (iy * sw + ix1) * 4;
        final i01 = (iy1 * sw + ix) * 4;
        final i11 = (iy1 * sw + ix1) * 4;
        final w00 = (1 - fx) * (1 - fy);
        final w10 = fx * (1 - fy);
        final w01 = (1 - fx) * fy;
        final w11 = fx * fy;
        for (var c = 0; c < 3; c++) {
          final value =
              srcBytes[i00 + c] * w00 +
              srcBytes[i10 + c] * w10 +
              srcBytes[i01 + c] * w01 +
              srcBytes[i11 + c] * w11;
          outBytes[o++] = value.round().clamp(0, 255);
        }
      }
    }
    return img.Image.fromBytes(
      width: outW,
      height: outH,
      bytes: outBytes.buffer,
      numChannels: 3,
      order: img.ChannelOrder.rgb,
    );
  }

  /// Heuristically finds the bright document quadrilateral on a darker
  /// background (phone photo of a sheet). Returns null for plain scanner
  /// backgrounds, uniform images or ambiguous scenes; callers fall back to
  /// automatic rectangular crop or manual four-corner adjustment.
  static ScanQuad? detectDocumentQuad(img.Image source) {
    if (source.width < 120 || source.height < 120) return null;
    final preview = _resizeForPreview(source, 360);
    final w = preview.width;
    final h = preview.height;
    if (w < 80 || h < 80) return null;
    final lum = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = preview.getPixel(x, y);
        lum[y * w + x] = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b)
            .round()
            .clamp(0, 255);
      }
    }
    final border = <int>[];
    for (var x = 0; x < w; x += 2) {
      border
        ..add(lum[x])
        ..add(lum[(h - 1) * w + x]);
    }
    for (var y = 0; y < h; y += 2) {
      border
        ..add(lum[y * w])
        ..add(lum[y * w + (w - 1)]);
    }
    border.sort();
    final bg = border[border.length ~/ 2];
    // Plain light scanner backgrounds are handled by autoCrop; only rectify
    // bright paper placed on a noticeably darker/coloured surface.
    if (bg > 205) return null;
    final center = <int>[];
    for (var y = h * 3 ~/ 10; y < h * 7 ~/ 10; y += 2) {
      for (var x = w * 3 ~/ 10; x < w * 7 ~/ 10; x += 2) {
        center.add(lum[y * w + x]);
      }
    }
    center.sort();
    final paper = center[center.length ~/ 2];
    final contrast = paper - bg;
    if (contrast < 35) return null;
    final threshold = (bg + contrast * 0.42).clamp(20, 240).toInt();
    bool fg(int x, int y) => lum[y * w + x] >= threshold;

    final leftPts = <({double x, double y})>[];
    final rightPts = <({double x, double y})>[];
    final minY = (h * 0.04).floor();
    final maxY = (h * 0.96).ceil();
    for (var y = minY; y <= maxY; y++) {
      var l = -1;
      var r = -1;
      for (var x = 0; x < w - 2; x++) {
        if (fg(x, y) && (fg(x + 1, y) || fg(x + 2, y))) {
          l = x;
          break;
        }
      }
      for (var x = w - 1; x >= 2; x--) {
        if (fg(x, y) && (fg(x - 1, y) || fg(x - 2, y))) {
          r = x;
          break;
        }
      }
      if (l >= 0 && r > l && r - l >= w * 0.3) {
        leftPts.add((x: l.toDouble(), y: y.toDouble()));
        rightPts.add((x: r.toDouble(), y: y.toDouble()));
      }
    }
    final topPts = <({double x, double y})>[];
    final bottomPts = <({double x, double y})>[];
    final minX = (w * 0.04).floor();
    final maxX = (w * 0.96).ceil();
    for (var x = minX; x <= maxX; x++) {
      var t = -1;
      var b = -1;
      for (var y = 0; y < h - 2; y++) {
        if (fg(x, y) && (fg(x, y + 1) || fg(x, y + 2))) {
          t = y;
          break;
        }
      }
      for (var y = h - 1; y >= 2; y--) {
        if (fg(x, y) && (fg(x, y - 1) || fg(x, y - 2))) {
          b = y;
          break;
        }
      }
      if (t >= 0 && b > t && b - t >= h * 0.3) {
        topPts.add((x: x.toDouble(), y: t.toDouble()));
        bottomPts.add((x: x.toDouble(), y: b.toDouble()));
      }
    }
    final rowsCount = maxY - minY + 1;
    final colsCount = maxX - minX + 1;
    if (leftPts.length < math.max(20, rowsCount * 0.35) ||
        topPts.length < math.max(20, colsCount * 0.35)) {
      return null;
    }
    final leftFit = _fitLine(
      leftPts,
      xAsFunctionOfY: true,
      tolerance: w * 0.025,
    );
    final rightFit = _fitLine(
      rightPts,
      xAsFunctionOfY: true,
      tolerance: w * 0.025,
    );
    final topFit = _fitLine(
      topPts,
      xAsFunctionOfY: false,
      tolerance: h * 0.025,
    );
    final bottomFit = _fitLine(
      bottomPts,
      xAsFunctionOfY: false,
      tolerance: h * 0.025,
    );
    if (leftFit == null ||
        rightFit == null ||
        topFit == null ||
        bottomFit == null) {
      return null;
    }
    if (leftFit.slope.abs() > 0.75 ||
        rightFit.slope.abs() > 0.75 ||
        topFit.slope.abs() > 0.75 ||
        bottomFit.slope.abs() > 0.75) {
      return null;
    }
    final minInliers = math.max(12, (rowsCount * 0.3).round());
    final minInliersX = math.max(12, (colsCount * 0.3).round());
    if (leftFit.inliers < minInliers ||
        rightFit.inliers < minInliers ||
        topFit.inliers < minInliersX ||
        bottomFit.inliers < minInliersX) {
      return null;
    }
    final corners = <({double x, double y})>[];
    for (final pair in [
      _intersectFits(leftFit, topFit),
      _intersectFits(rightFit, topFit),
      _intersectFits(rightFit, bottomFit),
      _intersectFits(leftFit, bottomFit),
    ]) {
      if (pair == null) return null;
      corners.add(pair);
    }
    final normalized = <ScanPoint>[];
    for (final c in corners) {
      final nx = c.x / (w - 1);
      final ny = c.y / (h - 1);
      if (nx < -0.02 || nx > 1.02 || ny < -0.02 || ny > 1.02) return null;
      normalized.add(ScanPoint(nx.clamp(0.0, 1.0), ny.clamp(0.0, 1.0)));
    }
    final quad = ScanQuad(
      topLeft: normalized[0],
      topRight: normalized[1],
      bottomRight: normalized[2],
      bottomLeft: normalized[3],
    ).clamped();
    if (quad.isFull || !quad.isValid) return null;
    if (quad.area < 0.12 || quad.area > 0.995) return null;
    return quad;
  }

  /// Sobel gradient-density bounding quad fallback for sheets photographed on
  /// light desks where simple brightness thresholding misses the page boundary.
  static ScanQuad? detectDocumentQuadByEdges(img.Image source) {
    final w = source.width;
    final h = source.height;
    if (w < 80 || h < 80) return null;
    const targetSide = 160;
    final scale = targetSide / math.max(w, h);
    final sw = math.max(24, (w * scale).round());
    final sh = math.max(24, (h * scale).round());
    final small = img.copyResize(source, width: sw, height: sh);
    final lum = List<int>.filled(sw * sh, 0);
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        final px = small.getPixel(x, y);
        lum[y * sw + x] = (px.r.toInt() * 3 + px.g.toInt() * 6 + px.b.toInt()) ~/ 10;
      }
    }
    final colHits = List<int>.filled(sw, 0);
    final rowHits = List<int>.filled(sh, 0);
    const edgeThreshold = 42;
    for (var y = 1; y < sh - 1; y++) {
      for (var x = 1; x < sw - 1; x++) {
        final gx = (lum[(y - 1) * sw + x + 1] + 2 * lum[y * sw + x + 1] + lum[(y + 1) * sw + x + 1]) -
            (lum[(y - 1) * sw + x - 1] + 2 * lum[y * sw + x - 1] + lum[(y + 1) * sw + x - 1]);
        final gy = (lum[(y + 1) * sw + x - 1] + 2 * lum[(y + 1) * sw + x] + lum[(y + 1) * sw + x + 1]) -
            (lum[(y - 1) * sw + x - 1] + 2 * lum[(y - 1) * sw + x] + lum[(y - 1) * sw + x + 1]);
        if (gx.abs() + gy.abs() >= edgeThreshold) {
          colHits[x]++;
          rowHits[y]++;
        }
      }
    }
    final minCol = math.max(4, (sh * 0.10).round());
    final minRow = math.max(4, (sw * 0.10).round());
    var left = 0;
    while (left < sw ~/ 2 && colHits[left] < minCol) {
      left++;
    }
    var right = sw - 1;
    while (right > sw ~/ 2 && colHits[right] < minCol) {
      right--;
    }
    var top = 0;
    while (top < sh ~/ 2 && rowHits[top] < minRow) {
      top++;
    }
    var bottom = sh - 1;
    while (bottom > sh ~/ 2 && rowHits[bottom] < minRow) {
      bottom--;
    }
    if (right - left < sw * 0.35 || bottom - top < sh * 0.35) return null;
    final quad = ScanQuad(
      topLeft: ScanPoint(left / (sw - 1), top / (sh - 1)),
      topRight: ScanPoint(right / (sw - 1), top / (sh - 1)),
      bottomRight: ScanPoint(right / (sw - 1), bottom / (sh - 1)),
      bottomLeft: ScanPoint(left / (sw - 1), bottom / (sh - 1)),
    ).clamped();
    if (quad.isFull || !quad.isValid || quad.area < 0.15 || quad.area > 0.96) {
      return null;
    }
    return quad;
  }

  /// Robust line fit: Theil-Sen median slope + least-squares refinement on
  /// inliers. For [xAsFunctionOfY] models x = slope*y + intercept, otherwise
  /// y = slope*x + intercept.
  static ({double slope, double intercept, int inliers})? _fitLine(
    List<({double x, double y})> pts, {
    required bool xAsFunctionOfY,
    required double tolerance,
  }) {
    if (pts.length < 4) return null;
    double u(({double x, double y}) p) => xAsFunctionOfY ? p.y : p.x;
    double v(({double x, double y}) p) => xAsFunctionOfY ? p.x : p.y;
    final ordered = List.of(pts)..sort((a, b) => u(a).compareTo(u(b)));
    final step = math.max(1, ordered.length ~/ 70);
    final sample = <({double x, double y})>[
      for (var i = 0; i < ordered.length; i += step) ordered[i],
    ];
    final slopes = <double>[];
    for (var i = 0; i < sample.length; i++) {
      for (var j = i + 1; j < sample.length; j++) {
        final du = u(sample[j]) - u(sample[i]);
        if (du.abs() < 4) continue;
        slopes.add((v(sample[j]) - v(sample[i])) / du);
      }
    }
    if (slopes.isEmpty) return null;
    slopes.sort();
    var slope = slopes[slopes.length ~/ 2];
    final intercepts = ordered.map((p) => v(p) - slope * u(p)).toList()..sort();
    var intercept = intercepts[intercepts.length ~/ 2];

    double residual(({double x, double y}) p) =>
        (v(p) - (slope * u(p) + intercept)).abs();
    final inliers = ordered.where((p) => residual(p) <= tolerance).toList();
    if (inliers.length >= 4) {
      var meanU = 0.0;
      var meanV = 0.0;
      for (final p in inliers) {
        meanU += u(p);
        meanV += v(p);
      }
      meanU /= inliers.length;
      meanV /= inliers.length;
      var cov = 0.0;
      var varU = 0.0;
      for (final p in inliers) {
        final du = u(p) - meanU;
        cov += du * (v(p) - meanV);
        varU += du * du;
      }
      if (varU > 1e-6) {
        slope = cov / varU;
        intercept = meanV - slope * meanU;
      }
    }
    final finalInliers = ordered.where((p) => residual(p) <= tolerance).length;
    return (slope: slope, intercept: intercept, inliers: finalInliers);
  }

  /// Intersects x = aL*y + bL with y = aT*x + bT.
  static ({double x, double y})? _intersectFits(
    ({double slope, double intercept, int inliers}) xOfY,
    ({double slope, double intercept, int inliers}) yOfX,
  ) {
    final denom = 1 - yOfX.slope * xOfY.slope;
    if (denom.abs() < 1e-4) return null;
    final y = (yOfX.slope * xOfY.intercept + yOfX.intercept) / denom;
    final x = xOfY.slope * y + xOfY.intercept;
    if (!x.isFinite || !y.isFinite) return null;
    return (x: x, y: y);
  }

  /// Rotates away a small detected skew. Returns [source] when no correction
  /// is needed or the image is too small/blank.
  static img.Image deskew(img.Image source) {
    if (source.width < 320 || source.height < 240) return source;
    final angle = estimateSkewAngle(source);
    if (angle == 0 || angle.abs() > 8.5) return source;
    final copy = img.Image.from(source);
    copy.backgroundColor = img.ColorRgb8(255, 255, 255);
    return img.copyRotate(
      copy,
      angle: -angle,
      interpolation: img.Interpolation.linear,
    );
  }

  /// Crops wide white margins around the document. Only triggers when all
  /// four borders look like plain paper and the crop keeps at least 25% of the
  /// original area.
  static img.Image autoCrop(img.Image source) {
    if (source.width < 240 || source.height < 240) return source;
    final preview = _resizeForPreview(source, 420);
    final w = preview.width;
    final h = preview.height;
    final lum = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = preview.getPixel(x, y);
        lum[y * w + x] = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round();
      }
    }
    var borderLight = 0;
    var borderTotal = 0;
    for (var x = 0; x < w; x++) {
      for (final y in [0, 1, h - 2, h - 1]) {
        if (y < 0 || y >= h) continue;
        borderTotal++;
        if (lum[y * w + x] > 210) borderLight++;
      }
    }
    for (var y = 0; y < h; y++) {
      for (final x in [0, 1, w - 2, w - 1]) {
        if (x < 0 || x >= w) continue;
        borderTotal++;
        if (lum[y * w + x] > 210) borderLight++;
      }
    }
    if (borderTotal == 0 || borderLight / borderTotal < 0.72) return source;

    bool rowInk(int y) {
      var dark = 0;
      for (var x = 0; x < w; x++) {
        if (lum[y * w + x] < 205) dark++;
      }
      return dark > math.max(1, (w * 0.004).floor());
    }

    bool colInk(int x) {
      var dark = 0;
      for (var y = 0; y < h; y++) {
        if (lum[y * w + x] < 205) dark++;
      }
      return dark > math.max(1, (h * 0.004).floor());
    }

    var top = 0;
    while (top < h && !rowInk(top)) {
      top++;
    }
    var bottom = h - 1;
    while (bottom > top && !rowInk(bottom)) {
      bottom--;
    }
    var left = 0;
    while (left < w && !colInk(left)) {
      left++;
    }
    var right = w - 1;
    while (right > left && !colInk(right)) {
      right--;
    }
    if (right <= left || bottom <= top) return source;
    final padX = math.max(4, (w * 0.012).round());
    final padY = math.max(4, (h * 0.012).round());
    left = math.max(0, left - padX);
    right = math.min(w - 1, right + padX);
    top = math.max(0, top - padY);
    bottom = math.min(h - 1, bottom + padY);
    final sx = source.width / w;
    final sy = source.height / h;
    final x0 = (left * sx).floor().clamp(0, source.width - 1);
    final y0 = (top * sy).floor().clamp(0, source.height - 1);
    final x1 = ((right + 1) * sx).ceil().clamp(x0 + 1, source.width);
    final y1 = ((bottom + 1) * sy).ceil().clamp(y0 + 1, source.height);
    final cw = x1 - x0;
    final ch = y1 - y0;
    if (cw * ch < source.width * source.height * 0.25) return source;
    if (cw >= source.width - 2 && ch >= source.height - 2) return source;
    return img.copyCrop(source, x: x0, y: y0, width: cw, height: ch);
  }

  /// Whether the integral image for [width]×[height] fits into unsigned
  /// 32-bit sums (true up to ~16.8 MP; Int64 is used for larger images).
  static bool shouldUseUint32Integral(int width, int height) =>
      width * height * 255 <= 0xFFFFFFFF;

  /// Adaptive local threshold (Bradley/Wellner style via integral image).
  /// Produces a pure black-on-white document image and handles shadows or
  /// uneven lighting much better than a single global threshold.
  static img.Image applyBw(img.Image source) {
    final w = source.width;
    final h = source.height;
    if (w <= 0 || h <= 0) return source;
    final gray = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = source.getPixel(x, y);
        gray[y * w + x] = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b)
            .round()
            .clamp(0, 255);
      }
    }
    final iw = w + 1;
    // Integral sums can exceed 2^31-1 on >8.4 MP scans (e.g. 3600x2400);
    // Uint32 covers up to 16.8 MP and Int64 is the safety fallback.
    final List<int> integral = shouldUseUint32Integral(w, h)
        ? Uint32List(iw * (h + 1))
        : Int64List(iw * (h + 1));
    for (var y = 0; y < h; y++) {
      var rowSum = 0;
      final srcRow = y * w;
      final prevRow = y * iw;
      final curRow = (y + 1) * iw;
      for (var x = 0; x < w; x++) {
        rowSum += gray[srcRow + x];
        integral[curRow + x + 1] = integral[prevRow + x + 1] + rowSum;
      }
    }
    final minSide = math.min(w, h);
    final radius = math.max(7, math.min(40, minSide ~/ 26));
    final out = img.Image(width: w, height: h, numChannels: 3);
    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - radius);
      final y1 = math.min(h - 1, y + radius);
      final rowTop = y0 * iw;
      final rowBottom = (y1 + 1) * iw;
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - radius);
        final x1 = math.min(w - 1, x + radius);
        final sum =
            integral[rowBottom + x1 + 1] -
            integral[rowTop + x1 + 1] -
            integral[rowBottom + x0] +
            integral[rowTop + x0];
        final area = (x1 - x0 + 1) * (y1 - y0 + 1);
        final mean = sum / area;
        final threshold = (mean * 0.85).clamp(25.0, 235.0);
        final v = gray[y * w + x] < threshold ? 0 : 255;
        out.setPixelRgb(x, y, v, v, v);
      }
    }
    return out;
  }

  /// Soft grayscale document look with auto-levels and unsharp sharpening.
  static img.Image applyGray(img.Image source) {
    var gray = img.grayscale(img.Image.from(source));
    gray = _autoLevels(gray, perChannel: false);
    return img.convolution(
      gray,
      filter: const [0, -1, 0, -1, 5, -1, 0, -1, 0],
      amount: 0.45,
    );
  }

  /// Color document enhancement: per-channel auto-levels, mild contrast and
  /// saturation boost, and a light unsharp pass.
  static img.Image applyColor(img.Image source) {
    var out = _autoLevels(img.Image.from(source), perChannel: true);
    out = img.adjustColor(
      out,
      contrast: 1.06,
      saturation: 1.04,
      brightness: 1.01,
    );
    return img.convolution(
      out,
      filter: const [0, -1, 0, -1, 5, -1, 0, -1, 0],
      amount: 0.35,
    );
  }

  /// Normalizes uneven illumination / shadows using a fast integral-image local
  /// background estimate (`pixel * 255 / max(bg, 1)`), preserving color hues.
  static img.Image removeShadows(img.Image source) {
    final w = source.width;
    final h = source.height;
    if (w < 8 || h < 8) return img.Image.from(source);
    final stride = w + 1;
    final intSum = List<int>.filled(stride * (h + 1), 0);
    for (var y = 0; y < h; y++) {
      var rowAcc = 0;
      for (var x = 0; x < w; x++) {
        final px = source.getPixel(x, y);
        final lum =
            (px.r.toInt() * 3 + px.g.toInt() * 6 + px.b.toInt()) ~/ 10;
        rowAcc += lum;
        intSum[(y + 1) * stride + (x + 1)] = intSum[y * stride + (x + 1)] + rowAcc;
      }
    }
    final radius = math.max(12, math.min(w, h) ~/ 14);
    final out = img.Image(width: w, height: h);
    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - radius);
      final y1 = math.min(h - 1, y + radius);
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - radius);
        final x1 = math.min(w - 1, x + radius);
        final area = (x1 - x0 + 1) * (y1 - y0 + 1);
        final sum = intSum[(y1 + 1) * stride + (x1 + 1)] -
            intSum[y0 * stride + (x1 + 1)] -
            intSum[(y1 + 1) * stride + x0] +
            intSum[y0 * stride + x0];
        final bg = math.max(36, sum ~/ area);
        final px = source.getPixel(x, y);
        final nr = ((px.r.toInt() * 248) ~/ bg).clamp(0, 255);
        final ng = ((px.g.toInt() * 248) ~/ bg).clamp(0, 255);
        final nb = ((px.b.toInt() * 248) ~/ bg).clamp(0, 255);
        out.setPixelRgb(x, y, nr, ng, nb);
      }
    }
    return out;
  }

  /// White background + crisp dark text while preserving blue/red stamps and
  /// handwritten signatures (`max(r,g,b) - min(r,g,b) >= 28`).
  static img.Image applyStamps(img.Image source) {
    final flat = removeShadows(source);
    final w = flat.width;
    final h = flat.height;
    final out = img.Image(width: w, height: h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = flat.getPixel(x, y);
        final r = px.r.toInt();
        final g = px.g.toInt();
        final b = px.b.toInt();
        final maxC = math.max(r, math.max(g, b));
        final minC = math.min(r, math.min(g, b));
        final chroma = maxC - minC;
        final lum = (r * 3 + g * 6 + b) ~/ 10;
        if (chroma >= 28 && lum < 228) {
          // Boost stamp/signature ink saturation cleanly.
          final avg = (r + g + b) ~/ 3;
          final sr = (avg + ((r - avg) * 1.45).round() - 10).clamp(0, 255);
          final sg = (avg + ((g - avg) * 1.45).round() - 10).clamp(0, 255);
          final sb = (avg + ((b - avg) * 1.45).round() - 10).clamp(0, 255);
          out.setPixelRgb(x, y, sr, sg, sb);
        } else if (lum >= 205) {
          out.setPixelRgb(x, y, 255, 255, 255);
        } else if (lum <= 125) {
          final ink = (lum * 0.45).round().clamp(0, 75);
          out.setPixelRgb(x, y, ink, ink, ink);
        } else {
          final stretched = (((lum - 125) * 255) ~/ 80).clamp(0, 255);
          out.setPixelRgb(x, y, stretched, stretched, stretched);
        }
      }
    }
    return out;
  }

  /// Splits a double-page spread (passport/book/contract) vertically into two
  /// separate page images.
  static (img.Image left, img.Image right) splitDoublePage(
    img.Image source, {
    double splitRatio = 0.5,
  }) {
    final w = source.width;
    final h = source.height;
    final clamped = splitRatio.clamp(0.2, 0.8);
    final mid = (w * clamped).round().clamp(1, w > 1 ? w - 1 : 1).toInt();
    final left = img.copyCrop(source, x: 0, y: 0, width: mid, height: h);
    final right = img.copyCrop(
      source,
      x: mid,
      y: 0,
      width: (w - mid) > 0 ? (w - mid) : 1,
      height: h,
    );
    return (left, right);
  }

  static img.Image apply(img.Image source, ScanFilterMode mode) =>
      switch (mode) {
        ScanFilterMode.bw => applyBw(source),
        ScanFilterMode.stamps => applyStamps(source),
        ScanFilterMode.gray => applyGray(source),
        ScanFilterMode.color => applyColor(source),
        ScanFilterMode.original => img.Image.from(source),
      };

  /// Preprocesses an image for OCR: orientation, moderate size cap/upscale,
  /// deskew, white-margin crop, then either adaptive black-on-white
  /// thresholding or grayscale auto-levels with mild sharpening.
  static img.Image prepareForOcr(
    img.Image source, {
    int maxDimension = 3600,
    bool deskew = true,
    bool autoCrop = true,
    bool grayscale = true,
    bool adaptiveThreshold = false,
    bool upscale = true,
  }) {
    var out = orientAndResize(source, maxDimension: maxDimension);
    final minSide = math.min(out.width, out.height);
    if (upscale && minSide > 0 && minSide < 900) {
      final factor = math.min(3.0, 900 / minSide);
      final targetW = (out.width * factor).round();
      final targetH = (out.height * factor).round();
      if (math.max(targetW, targetH) <= maxDimension + 400) {
        out = img.copyResize(
          out,
          width: targetW,
          height: targetH,
          interpolation: img.Interpolation.linear,
        );
      }
    }
    if (deskew) out = ScanFilters.deskew(out);
    if (autoCrop) out = ScanFilters.autoCrop(out);
    if (adaptiveThreshold) return applyBw(out);
    if (!grayscale) return out;
    var prepared = _autoLevels(img.grayscale(out), perChannel: false);
    prepared = img.convolution(
      prepared,
      filter: const [0, -1, 0, -1, 5, -1, 0, -1, 0],
      amount: 0.35,
    );
    return prepared;
  }

  static Uint8List? processToJpeg(
    Uint8List source, {
    ScanProcessOptions options = const ScanProcessOptions(),
  }) {
    final decoded = img.decodeImage(source);
    if (decoded == null) return null;
    var image = orientAndResize(decoded, maxDimension: options.maxDimension);
    if (options.autoStraighten) image = deskew(image);
    if (options.autoCrop) image = autoCrop(image);
    final out = apply(image, options.filter);
    return Uint8List.fromList(
      img.encodeJpg(out, quality: options.jpegQuality.clamp(50, 98)),
    );
  }

  static img.Image _resizeForPreview(img.Image source, int maxSide) {
    final longest = math.max(source.width, source.height);
    if (longest <= maxSide) return img.Image.from(source);
    final ratio = maxSide / longest;
    return img.copyResize(
      source,
      width: math.max(1, (source.width * ratio).round()),
      height: math.max(1, (source.height * ratio).round()),
      interpolation: img.Interpolation.average,
    );
  }

  static int _otsuThreshold(Uint8List gray) {
    final hist = List<int>.filled(256, 0);
    for (final v in gray) {
      hist[v]++;
    }
    final total = gray.length;
    var sumAll = 0.0;
    for (var i = 0; i < 256; i++) {
      sumAll += i * hist[i];
    }
    var sumB = 0.0;
    var wB = 0;
    var maxVar = -1.0;
    var threshold = 128;
    for (var i = 0; i < 256; i++) {
      wB += hist[i];
      if (wB == 0) continue;
      final wF = total - wB;
      if (wF == 0) break;
      sumB += i * hist[i];
      final mB = sumB / wB;
      final mF = (sumAll - sumB) / wF;
      final between = wB * wF * (mB - mF) * (mB - mF);
      if (between > maxVar) {
        maxVar = between;
        threshold = i;
      }
    }
    return threshold;
  }

  /// Stretches the 1st..99th percentile range to 0..255. Histograms are
  /// sampled on a grid for speed (large 12 MP photos stay smooth in isolates).
  static img.Image _autoLevels(img.Image source, {required bool perChannel}) {
    final w = source.width;
    final h = source.height;
    if (w == 0 || h == 0) return source;
    final sampleStep = math.max(1, math.sqrt(w * h / 60000).round());
    final histR = List<int>.filled(256, 0);
    final histG = List<int>.filled(256, 0);
    final histB = List<int>.filled(256, 0);
    final histL = List<int>.filled(256, 0);
    for (var y = 0; y < h; y += sampleStep) {
      for (var x = 0; x < w; x += sampleStep) {
        final p = source.getPixel(x, y);
        final r = p.r.toInt().clamp(0, 255);
        final g = p.g.toInt().clamp(0, 255);
        final b = p.b.toInt().clamp(0, 255);
        histR[r]++;
        histG[g]++;
        histB[b]++;
        if (!perChannel) {
          histL[(0.299 * r + 0.587 * g + 0.114 * b).round()]++;
        }
      }
    }
    ({int lo, int hi}) bounds(List<int> hist) {
      var total = 0;
      for (final c in hist) {
        total += c;
      }
      if (total == 0) return (lo: 0, hi: 255);
      final lowCut = (total * 0.01).floor();
      final highCut = (total * 0.99).ceil();
      var acc = 0;
      var lo = 0;
      for (var i = 0; i < 256; i++) {
        acc += hist[i];
        if (acc > lowCut) {
          lo = i;
          break;
        }
      }
      acc = 0;
      var hi = 255;
      for (var i = 0; i < 256; i++) {
        acc += hist[i];
        if (acc >= highCut) {
          hi = i;
          break;
        }
      }
      // Do not over-stretch nearly flat patches (avoids amplifying noise).
      if (hi - lo < 12) return (lo: 0, hi: 255);
      return (lo: lo, hi: hi);
    }

    final rb = bounds(histR);
    final gb = bounds(histG);
    final bb = bounds(histB);
    final lb = perChannel ? rb : bounds(histL);
    final out = img.Image(width: w, height: h, numChannels: 3);
    int scale(int v, int lo, int hi) =>
        hi <= lo ? v : ((v - lo) * 255 / (hi - lo)).round().clamp(0, 255);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = source.getPixel(x, y);
        final r = p.r.toInt().clamp(0, 255);
        final g = p.g.toInt().clamp(0, 255);
        final b = p.b.toInt().clamp(0, 255);
        if (perChannel) {
          out.setPixelRgb(
            x,
            y,
            scale(r, rb.lo, rb.hi),
            scale(g, gb.lo, gb.hi),
            scale(b, bb.lo, bb.hi),
          );
        } else {
          out.setPixelRgb(
            x,
            y,
            scale(r, lb.lo, lb.hi),
            scale(g, lb.lo, lb.hi),
            scale(b, lb.lo, lb.hi),
          );
        }
      }
    }
    return out;
  }
}
