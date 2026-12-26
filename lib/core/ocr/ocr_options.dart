/// Preprocessing profile applied to photos before OCR.
enum OcrPreprocessMode { auto, contrast, document, off }

extension OcrPreprocessModeX on OcrPreprocessMode {
  String get labelRu => switch (this) {
    OcrPreprocessMode.auto => 'Авто',
    OcrPreprocessMode.contrast => 'Контраст',
    OcrPreprocessMode.document => 'Ч/Б документ',
    OcrPreprocessMode.off => 'Без обработки',
  };

  String get descriptionRu => switch (this) {
    OcrPreprocessMode.auto => 'Выравнивание перекоса, обрезка белых полей и контраст; при плохом результате автоматический повтор в режиме «Ч/Б документ»',
    OcrPreprocessMode.contrast => 'Оттенки серого с растяжкой уровней и лёгкой резкостью — бережно для печатей и фото',
    OcrPreprocessMode.document => 'Адаптивное чёрно-белое усиление — лучший выбор для печатного текста и бланков',
    OcrPreprocessMode.off =>
      'Только ориентация EXIF и ограничение размера; без коррекции изображения',
  };

  static OcrPreprocessMode parse(String? raw) {
    for (final mode in OcrPreprocessMode.values) {
      if (mode.name == raw) return mode;
    }
    return OcrPreprocessMode.auto;
  }
}

/// Offline OCR tuning stored in local [AppSettings] (never document content).
///
/// These options only control how the bundled engines (Tesseract 5 on
/// Android/iOS/Linux and Windows.Media.Ocr on Windows) preprocess and read
/// images. No network calls are ever made.
class OcrOptions {
  const OcrOptions({
    this.languages = 'rus+eng',
    this.psm = 6,
    this.preprocess = OcrPreprocessMode.auto,
    this.autoCrop = true,
    this.deskew = true,
    this.retryLowQuality = true,
    this.autoRotate90 = true,
    this.maxRasterPages = 40,
    this.rasterDpi = 250,
    this.jpegQuality = 93,
  });

  /// Tesseract language list: `rus+eng`, `rus` or `eng`.
  final String languages;

  /// Tesseract page segmentation mode (3, 4, 6, 7, 11).
  final int psm;

  final OcrPreprocessMode preprocess;
  final bool autoCrop;
  final bool deskew;

  /// Runs a second pass with a different preprocessing/PSM when the first
  /// pass is empty or has low recognizability.
  final bool retryLowQuality;

  /// Tests 90°/180°/270° rotations automatically when the initial OCR pass is
  /// weak or empty (fixes upside-down or sideways scans).
  final bool autoRotate90;

  /// Maximum number of scanned PDF pages sent to OCR per file.
  final int maxRasterPages;

  /// Rasterization DPI for scanned PDF pages.
  final double rasterDpi;

  final int jpegQuality;

  static const List<String> supportedLanguages = ['rus+eng', 'rus', 'eng'];
  static const Map<String, String> languageLabels = {
    'rus+eng': 'Русский + English',
    'rus': 'Русский',
    'eng': 'English',
  };

  static const List<int> supportedPsm = [3, 4, 6, 7, 11];
  static const Map<int, String> psmLabels = {
    3: 'Авто (разные блоки)',
    4: 'Колонка текста',
    6: 'Единый блок документа',
    7: 'Одна строка',
    11: 'Разрозненный текст',
  };

  String get normalizedLanguages =>
      supportedLanguages.contains(languages) ? languages : 'rus+eng';

  int get normalizedPsm => supportedPsm.contains(psm) ? psm : 6;

  int get normalizedMaxRasterPages => maxRasterPages.clamp(1, 500);

  double get normalizedRasterDpi => rasterDpi.clamp(150.0, 300.0);

  int get normalizedJpegQuality => jpegQuality.clamp(70, 96);

  /// Alternate PSM for the retry pass.
  int get retryPsm => switch (normalizedPsm) {
    3 => 6,
    6 => 3,
    _ => 6,
  };

  OcrOptions copyWith({
    String? languages,
    int? psm,
    OcrPreprocessMode? preprocess,
    bool? autoCrop,
    bool? deskew,
    bool? retryLowQuality,
    bool? autoRotate90,
    int? maxRasterPages,
    double? rasterDpi,
    int? jpegQuality,
  }) => OcrOptions(
    languages: languages ?? this.languages,
    psm: psm ?? this.psm,
    preprocess: preprocess ?? this.preprocess,
    autoCrop: autoCrop ?? this.autoCrop,
    deskew: deskew ?? this.deskew,
    retryLowQuality: retryLowQuality ?? this.retryLowQuality,
    autoRotate90: autoRotate90 ?? this.autoRotate90,
    maxRasterPages: maxRasterPages ?? this.maxRasterPages,
    rasterDpi: rasterDpi ?? this.rasterDpi,
    jpegQuality: jpegQuality ?? this.jpegQuality,
  );

  Map<String, dynamic> toJson() => {
    'languages': normalizedLanguages,
    'psm': normalizedPsm,
    'preprocess': preprocess.name,
    'auto_crop': autoCrop,
    'deskew': deskew,
    'retry_low_quality': retryLowQuality,
    'auto_rotate_90': autoRotate90,
    'max_raster_pages': normalizedMaxRasterPages,
    'raster_dpi': normalizedRasterDpi,
    'jpeg_quality': normalizedJpegQuality,
  };

  factory OcrOptions.fromJson(Map<String, dynamic> json) => OcrOptions(
    languages: json['languages']?.toString() ?? 'rus+eng',
    psm: (json['psm'] as num?)?.toInt() ?? 6,
    preprocess: OcrPreprocessModeX.parse(json['preprocess']?.toString()),
    autoCrop: json['auto_crop'] != false,
    deskew: json['deskew'] != false,
    retryLowQuality: json['retry_low_quality'] != false,
    autoRotate90: json['auto_rotate_90'] != false,
    maxRasterPages: (json['max_raster_pages'] as num?)?.toInt() ?? 40,
    rasterDpi: (json['raster_dpi'] as num?)?.toDouble() ?? 250,
    jpegQuality: (json['jpeg_quality'] as num?)?.toInt() ?? 93,
  );

  @override
  bool operator ==(Object other) =>
      other is OcrOptions &&
      other.languages == languages &&
      other.psm == psm &&
      other.preprocess == preprocess &&
      other.autoCrop == autoCrop &&
      other.deskew == deskew &&
      other.retryLowQuality == retryLowQuality &&
      other.autoRotate90 == autoRotate90 &&
      other.maxRasterPages == maxRasterPages &&
      other.rasterDpi == rasterDpi &&
      other.jpegQuality == jpegQuality;

  @override
  int get hashCode => Object.hash(
    languages,
    psm,
    preprocess,
    autoCrop,
    deskew,
    retryLowQuality,
    autoRotate90,
    maxRasterPages,
    rasterDpi,
    jpegQuality,
  );
}
