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

/// Levels 2–3: keyword taxonomy scoring + hierarchical parent→child boost +
/// cross-folder IDF-weighted local TF-IDF/Naive-Bayes term counts stored in
/// SQLite and updated on every manual move.
class LocalClassifier {
  const LocalClassifier();

  /// Returns top-ranked candidates (best first) across [folderIds].
  List<ClassifierScore> rank({
    required Map<String, int> docTermCounts,
    required Iterable<ClassifierTerm> terms,
    Iterable<String>? folderIds,
    Map<String, String?> parentByFolderId = const {},
    Map<String, String> folderNamesById = const {},
    int limit = 3,
  }) {
    final byFolder = <String, List<ClassifierTerm>>{};
    final termDocFreq = <String, int>{};
    for (final term in terms) {
      if (folderIds != null && !folderIds.contains(term.folderId)) continue;
      byFolder.putIfAbsent(term.folderId, () => []).add(term);
      termDocFreq[term.term] = (termDocFreq[term.term] ?? 0) + 1;
    }
    final totalFolders = math.max(1, byFolder.length);

    int repetitionsOf(ClassifierTerm term) {
      final direct = docTermCounts[term.term];
      if (direct != null && direct > 0) return direct;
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

    double idf(String term) {
      final df = termDocFreq[term] ?? 1;
      return math.log((totalFolders + 1.0) / (df + 1.0)) + 1.0;
    }

    final taxonomyScores = <String, ClassifierScore>{};
    final learnedScores = <String, ClassifierScore>{};
    final rawByFolder = <String, double>{};

    for (final entry in byFolder.entries) {
      var manualRaw = 0.0;
      var learnedRaw = 0.0;
      final matchedManual = <String>[];
      final matchedLearned = <String>[];
      for (final term in entry.value) {
        final repetitions = repetitionsOf(term);
        if (repetitions == 0) continue;
        final termIdf = byFolder.length > 1 ? idf(term.term).clamp(0.85, 2.2) : 1.0;
        if (term.manualWeight != 0) {
          final boost = 1.0 + math.min(3, math.max(0, repetitions - 1)) * 0.15;
          manualRaw += term.manualWeight * boost * termIdf;
          if (term.manualWeight > 0) matchedManual.add(term.term);
        }
        if (term.learnedCount > 0) {
          final phraseBonus = term.term.contains(' ') ? 1.35 : 1.0;
          learnedRaw +=
              (1.0 + math.log(1.0 + term.learnedCount)) * phraseBonus * termIdf;
          matchedLearned.add(term.term);
        }
      }
      // Subtle folder-name match signal when taxonomy keywords are sparse.
      if (manualRaw == 0 && learnedRaw == 0 && folderNamesById.isNotEmpty) {
        final fname = folderNamesById[entry.key];
        if (fname != null && fname.trim().isNotEmpty) {
          final tokens = TextTokenizer.tokenize(fname);
          final matched = [
            for (final t in tokens)
              if ((docTermCounts[t] ?? 0) > 0) t,
          ];
          if (matched.length >= 2 ||
              (tokens.length == 1 && matched.length == 1)) {
            manualRaw = matched.length * 0.65;
            matchedManual.addAll(matched);
          }
        }
      }
      rawByFolder[entry.key] = manualRaw > 0 ? manualRaw : learnedRaw;
      if (manualRaw > 0) {
        final conf = (manualRaw / (manualRaw + 1.2)).clamp(0.0, 0.95);
        taxonomyScores[entry.key] = ClassifierScore(
          folderId: entry.key,
          confidence: conf,
          source: 'taxonomy',
          reason: 'Ключевые слова: ${matchedManual.take(4).join(', ')}',
          matchedTerms: matchedManual,
        );
      } else if (manualRaw <= 0 && learnedRaw > 0) {
        final effective = math.max(0.0, learnedRaw + manualRaw);
        final conf = (effective / (effective + 3.0) * 0.85).clamp(0.0, 0.85);
        learnedScores[entry.key] = ClassifierScore(
          folderId: entry.key,
          confidence: conf,
          source: 'ml_tfidf',
          reason: 'Локальное обучение: ${matchedLearned.take(4).join(', ')}',
          matchedTerms: matchedLearned,
        );
      }
    }

    // Hierarchical parent -> child boost: when a parent category matches, give
    // matching child subfolders a small boost so specific leaves win cleanly.
    final sourceMap = taxonomyScores.isNotEmpty ? taxonomyScores : learnedScores;
    if (sourceMap.isEmpty) return const [];
    final boosted = <ClassifierScore>[];
    for (final score in sourceMap.values) {
      var conf = score.confidence;
      final parentId = parentByFolderId[score.folderId];
      if (parentId != null && (rawByFolder[parentId] ?? 0) > 0) {
        conf = (conf + 0.04).clamp(0.0, 0.95);
      }
      boosted.add(
        ClassifierScore(
          folderId: score.folderId,
          confidence: conf,
          source: score.source,
          reason: score.reason,
          matchedTerms: score.matchedTerms,
        ),
      );
    }
    boosted.sort((a, b) => b.confidence.compareTo(a.confidence));
    return boosted.take(limit).toList();
  }

  /// Returns the best positive score among [folderIds] (or all terms).
  ClassifierScore? best({
    required Map<String, int> docTermCounts,
    required Iterable<ClassifierTerm> terms,
    Iterable<String>? folderIds,
    Map<String, String?> parentByFolderId = const {},
    Map<String, String> folderNamesById = const {},
  }) {
    final ranked = rank(
      docTermCounts: docTermCounts,
      terms: terms,
      folderIds: folderIds,
      parentByFolderId: parentByFolderId,
      folderNamesById: folderNamesById,
      limit: 1,
    );
    return ranked.isEmpty ? null : ranked.first;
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
