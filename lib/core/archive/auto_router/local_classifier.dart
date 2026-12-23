import 'dart:math' as math;

import 'text_tokenizer.dart';

/// One `folder_classifier_terms` row used by the local classifier.
class ClassifierTerm {
  const ClassifierTerm({
    required this.folderId,
    required this.term,
    this.manualWeight = 0,
    this.learnedCount = 0,
  });

  final String folderId;
  final String term;
  final double manualWeight;
  final int learnedCount;
}

class ClassifierScore {
  const ClassifierScore({
    required this.folderId,
    required this.confidence,
    required this.source,
    required this.reason,
    required this.matchedTerms,
  });

  final String folderId;
  final double confidence;
  final String source; // taxonomy | ml_tfidf
  final String reason;
  final List<String> matchedTerms;
}

/// Levels 2–3: keyword taxonomy scoring + local TF-IDF/Naive-Bayes-style
/// learned term counts, stored in SQLite and updated on every manual move.
class LocalClassifier {
  const LocalClassifier();

  /// Returns the best positive score among [folderIds] (or all terms).
  ClassifierScore? best({
    required Map<String, int> docTermCounts,
    required Iterable<ClassifierTerm> terms,
    Iterable<String>? folderIds,
  }) {
    final byFolder = <String, List<ClassifierTerm>>{};
    for (final term in terms) {
      if (folderIds != null && !folderIds.contains(term.folderId)) continue;
      byFolder.putIfAbsent(term.folderId, () => []).add(term);
    }
    ClassifierScore? bestTaxonomy;
    ClassifierScore? bestLearned;
    int repetitionsOf(ClassifierTerm term) {
      final direct = docTermCounts[term.term];
      if (direct != null && direct > 0) return direct;
      // Multi-word preset phrases of 3+ tokens: only unigrams/bigrams are
      // stored as counts, so require every component token and use the
      // minimum frequency for the repetition boost. Two-word phrases keep
      // exact bigram matching to avoid false positives.
      final parts = term.term
          .split(' ')
          .where((e) => e.trim().isNotEmpty)
          .toList();
      if (parts.length < 3) return 0;
      var minCount = 1 << 30;
      for (final part in parts) {
        final count = docTermCounts[part] ?? 0;
        if (count <= 0) return 0;
        if (count < minCount) minCount = count;
      }
      return minCount == (1 << 30) ? 0 : minCount;
    }

    for (final entry in byFolder.entries) {
      var manualRaw = 0.0;
      var learnedRaw = 0.0;
      final matchedManual = <String>[];
      final matchedLearned = <String>[];
      for (final term in entry.value) {
        final repetitions = repetitionsOf(term);
        if (repetitions == 0) continue;
        if (term.manualWeight != 0) {
          final boost = 1.0 + math.min(3, math.max(0, repetitions - 1)) * 0.15;
          manualRaw += term.manualWeight * boost;
          if (term.manualWeight > 0) matchedManual.add(term.term);
        }
        if (term.learnedCount > 0) {
          // TF-IDF-ish smoothing over on-device counts; phrases also get a
          // small specificity bonus over single tokens.
          final phraseBonus = term.term.contains(' ') ? 1.35 : 1.0;
          learnedRaw += (1.0 + math.log(1.0 + term.learnedCount)) * phraseBonus;
          matchedLearned.add(term.term);
        }
      }
      if (manualRaw > 0) {
        final conf = (manualRaw / (manualRaw + 1.2)).clamp(0.0, 0.95);
        if (bestTaxonomy == null || conf > bestTaxonomy.confidence) {
          bestTaxonomy = ClassifierScore(
            folderId: entry.key,
            confidence: conf,
            source: 'taxonomy',
            reason: 'Ключевые слова: ${matchedManual.take(4).join(', ')}',
            matchedTerms: matchedManual,
          );
        }
      } else if (manualRaw <= 0 && learnedRaw > 0) {
        // Negative manual weights damp learned confidence.
        final effective = math.max(0.0, learnedRaw + manualRaw);
        final conf = (effective / (effective + 3.0) * 0.85).clamp(0.0, 0.85);
        if (bestLearned == null || conf > bestLearned.confidence) {
          bestLearned = ClassifierScore(
            folderId: entry.key,
            confidence: conf,
            source: 'ml_tfidf',
            reason: 'Локальное обучение: ${matchedLearned.take(4).join(', ')}',
            matchedTerms: matchedLearned,
          );
        }
      }
    }
    if (bestTaxonomy != null) return bestTaxonomy;
    return bestLearned;
  }

  /// Computes token deltas for feedback: chosen folder +1, rejected -1.
  static Map<String, int> feedbackTerms(
    Map<String, int> docTermCounts, {
    double weight = 1.0,
  }) {
    final out = <String, int>{};
    for (final entry in docTermCounts.entries) {
      final delta = (entry.value * weight).round();
      if (delta == 0) continue;
      out[entry.key] = delta.clamp(-5, 5);
    }
    return out;
  }

  static Map<String, int> termsForText(String text) =>
      TextTokenizer.documentTermCounts(title: text);
}
