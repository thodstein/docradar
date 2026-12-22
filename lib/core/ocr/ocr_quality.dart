import 'dart:math' as math;

/// Result of the heuristic 0–100 scan/OCR quality assessment.
class OcrQualityResult {
  const OcrQualityResult(this.score, this.reason);
  final int score;
  final String? reason;
  bool get isLow => score < 40;
}

/// Heuristic readability score based on recognized word density, OCR
/// confidence, non-garbage character ratio and image resolution. A score
/// below 40 flags a low-quality scan or recognition.
class OcrQualityEvaluator {
  const OcrQualityEvaluator();

  static const lowQualityMessage =
      'Низкое качество скана — проверьте читаемость';

  static final _wordlike = RegExp(r'[А-Яа-яЁёA-Za-z]{2,}');
  // NOTE: Dart's `\b`/`\w` are ASCII-only, so Cyrillic words are matched with
  // explicit Unicode letter classes instead.
  static final _meaningfulRu = RegExp(
    r'(?:^|[^А-Яа-яЁёA-Za-z])(?:документ|срок|дата|выдан|номер|предписани|требован|ответ|договор|полис|паспорт|удостоверен|действител|орган|организац|сотрудник|владелец|рубл|дня|дней|год|месяц|акт|проверк|работ|услуг|сч[её]т|оплат|подпис|адрес|телефон|инн|огрн|снилс|вин|госномер|запрос|уведомлен|приказ|решен|суд|штраф|постановлен|протокол|лицензи|страховател|застрахован|получател|сообщен)[А-Яа-яЁё]*',
    caseSensitive: false,
    multiLine: true,
  );
  static final _nonSpace = RegExp(r'\S');
  static final _alnum = RegExp(r'[А-Яа-яЁёA-Za-z0-9]');
  static final _repeat = RegExp(r'(.)\1{4,}');

  /// [meanConfidence] accepts either a 0..1 fraction or a 0..100 Tesseract
  /// average confidence percentage.
  OcrQualityResult evaluate({
    required String text,
    double? meanConfidence,
    int? imageWidth,
    int? imageHeight,
    bool textLayer = false,
  }) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) {
      return const OcrQualityResult(0, lowQualityMessage);
    }

    final lettersAndDigits = cleaned.replaceAll(RegExp(r'\s+'), '').length;

    // 1) Text volume: 0–25.
    final volumeScore = (lettersAndDigits / 120 * 25).clamp(0, 25).toDouble();

    // 2) Recognized word-likeness and dictionary-ish hints: 0–30.
    final words = _wordlike
        .allMatches(cleaned)
        .map((m) => m.group(0)!)
        .toList();
    final meaningful = _meaningfulRu.allMatches(cleaned).length;
    final wordDensity = lettersAndDigits == 0
        ? 0.0
        : (words.join().length / lettersAndDigits).clamp(0.0, 1.0);
    final lexical = words.isEmpty
        ? 0.0
        : (meaningful / words.length).clamp(0.0, 1.0);
    final textComponent = (wordDensity * 12) + (lexical * 18);

    // 3) Recognition confidence: 0–30. When the engine does not report
    // confidence, fall back to the word-likeness heuristic.
    double confidence;
    if (meanConfidence != null && meanConfidence.isFinite) {
      confidence = meanConfidence > 1.0
          ? (meanConfidence / 100.0).clamp(0.0, 1.0)
          : meanConfidence.clamp(0.0, 1.0);
    } else if (textLayer) {
      confidence = 0.96;
    } else {
      confidence = (0.45 + wordDensity * 0.3 + lexical * 0.25).clamp(0.0, 1.0);
    }
    final confidenceScore = confidence * 30;

    // 4) Resolution: 0–15.
    double resolutionScore;
    if (imageWidth == null ||
        imageHeight == null ||
        imageWidth <= 0 ||
        imageHeight <= 0) {
      resolutionScore = textLayer ? 15 : 9;
    } else {
      final minSide = math.min(imageWidth, imageHeight);
      resolutionScore = (minSide / 1000 * 15).clamp(0, 15).toDouble();
    }

    // 5) Garbage / noise penalty: stray symbols, control chars, long repeats.
    final nonSpaceCount = _nonSpace.allMatches(cleaned).length;
    final alnumCount = _alnum.allMatches(cleaned).length;
    final meaningfulRatio = nonSpaceCount == 0
        ? 0.0
        : alnumCount / nonSpaceCount;
    var penalty = 0.0;
    if (meaningfulRatio < 0.72) {
      penalty += (0.72 - meaningfulRatio) * 35;
    }
    final repeats = _repeat.allMatches(cleaned).length;
    if (repeats > 0) penalty += math.min(15.0, repeats * 3.0);

    final rawScore =
        textComponent +
        confidenceScore +
        volumeScore +
        resolutionScore -
        penalty;
    var score =
        (words.isEmpty &&
                    meanConfidence == null &&
                    textComponent == 0 &&
                    cleaned.length > 20
                ? math.min(rawScore, 20)
                : rawScore)
            .round()
            .clamp(0, 100);
    if (words.isEmpty && cleaned.length > 20) {
      score = math.min(score, 35);
    }
    if (cleaned.length < 12) {
      score = math.min(score, 25);
    }
    if (penalty > 0 && wordDensity < 0.35) {
      score = math.min(score, 35);
    }
    return OcrQualityResult(score, score < 40 ? lowQualityMessage : null);
  }
}
