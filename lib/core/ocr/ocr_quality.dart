import 'dart:math' as math;

/// Result of the heuristic 0–100 scan/OCR quality assessment.
class OcrQualityResult {
  const OcrQualityResult(this.score, this.reason);
  final int score;
  final String? reason;
  bool get isLow => score < 40;
}

/// Heuristic readability score based on recognized word density, mean OCR
/// confidence and image resolution. A score below 40 flags a low-quality scan.
class OcrQualityEvaluator {
  const OcrQualityEvaluator();

  static const lowQualityMessage = 'Низкое качество скана — проверьте читаемость';

  static final _wordlike = RegExp(r'[А-Яа-яЁёA-Za-z]{2,}');
  static final _meaningfulRu = RegExp(
    r'\b(?:документ|срок|дата|выдан|номер|предписание|требован|ответ|договор|полис|паспорт|удостоверен|действител|орган|организац|сотрудник|владелец|рубл|дня|дней|год|месяц|акт|проверк|работ|услуг|счёт|счет|оплат|подпис|адрес|телефон|инн|огрн|серия)\w*',
    caseSensitive: false,
  );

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

    // 1) Text volume: 0–30.
    final lettersAndDigits = cleaned.replaceAll(RegExp(r'\s+'), '').length;
    final volumeScore = (lettersAndDigits / 120 * 30).clamp(0, 30).toDouble();

    // 2) Recognized word-likeness and dictionary-ish hints: 0–40.
    final words = _wordlike.allMatches(cleaned).map((m) => m.group(0)!).toList();
    final meaningful = _meaningfulRu.allMatches(cleaned).length;
    final wordDensity = lettersAndDigits == 0 ? 0.0 : (words.join().length / lettersAndDigits).clamp(0.0, 1.0);
    final lexical = words.isEmpty ? 0.0 : (meaningful / words.length).clamp(0.0, 1.0);
    final textScoreRaw = (wordDensity * 18) + (lexical * 22);
    final confidence = meanConfidence ??
        (textLayer ? 0.96 : (0.45 + wordDensity * 0.25 + lexical * 0.25).clamp(0.0, 1.0));
    final confidenceScore = (confidence.clamp(0.0, 1.0) * 40);

    // 3) Resolution: 0–20.
    double resolutionScore;
    if (imageWidth == null || imageHeight == null || imageWidth <= 0 || imageHeight <= 0) {
      resolutionScore = textLayer ? 20 : 12;
    } else {
      final minSide = math.min(imageWidth, imageHeight);
      resolutionScore = (minSide / 1000 * 20).clamp(0, 20).toDouble();
    }

    final useTextScore = meanConfidence == null && !textLayer ? (textScoreRaw * 0.55 + confidenceScore) : confidenceScore;
    var score = (volumeScore + useTextScore + resolutionScore).round().clamp(0, 100);
    if (words.isEmpty && cleaned.length > 20) {
      score = math.min(score, 35);
    }
    if (cleaned.length < 12) {
      score = math.min(score, 25);
    }
    return OcrQualityResult(score, score < 40 ? lowQualityMessage : null);
  }
}
