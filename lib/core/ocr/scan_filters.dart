import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Visual presets available in the built-in document scanner.
enum ScanFilterMode { bw, gray, color, original }

extension ScanFilterModeX on ScanFilterMode {
  String get labelRu => switch (this) {
    ScanFilterMode.bw => 'Ч/Б документ',
    ScanFilterMode.gray => 'Серый документ',
    ScanFilterMode.color => 'Цветной документ',
    ScanFilterMode.original => 'Оригинал',
  };

  String get shortLabelRu => switch (this) {
    ScanFilterMode.bw => 'Ч/Б',
    ScanFilterMode.gray => 'Серый',
    ScanFilterMode.color => 'Цвет',
    ScanFilterMode.original => 'Оригинал',
  };

  String get descriptionRu => switch (this) {
    ScanFilterMode.bw =>
      'Адаптивное чёрно-белое усиление: ровный белый фон даже при тенях',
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

/// Pure-Dart offline image conditioning for the scanner and OCR pipeline.
///
/// All operations are deterministic (no network, no native OpenCV):
/// * EXIF orientation + size cap;
/// * automatic white-margin crop after edge detection on a small preview;
/// * small-angle deskew by projection-profile variance;
/// * adaptive local threshold (integral image) for clean "Ч/Б документ" scans;
/// * contrast/sharpening enhancement for gray and colour documents.
class ScanFilters {
  ScanFilters._();

  static const int defaultMaxDimension = 3000;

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

  static img.Image apply(img.Image source, ScanFilterMode mode) =>
      switch (mode) {
        ScanFilterMode.bw => applyBw(source),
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
