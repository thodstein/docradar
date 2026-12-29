import 'dart:math' as math;

import '../archive/auto_router/text_tokenizer.dart';

class FuzzySearchDocument {
  const FuzzySearchDocument({
    required this.id,
    required this.title,
    this.asnNumber,
    this.metadata = '',
    this.pages = const [],
  });

  final String id;
  final String title;
  final int? asnNumber;
  final String metadata;

  /// Optional 1-indexed page texts (index 0 => page 1).
  final List<String> pages;
}

class FuzzySearchHit {
  const FuzzySearchHit({
    required this.documentId,
    required this.title,
    this.asnNumber,
    required this.pageNumber,
    required this.snippet,
    required this.score,
  });

  final String documentId;
  final String title;
  final int? asnNumber;
  final int pageNumber;
  final String snippet;
  final double score;
}

/// Pure-Dart BM25 + Russian Snowball stemmer + Levenshtein fuzzy search index
/// compensating for OCR typos (Dart counterpart to `tantivy`, TZ v2.0 §5.2/§6).
class FuzzyBm25Index {
  FuzzyBm25Index._(this._entries, this._df, this._avgDocLen);

  final List<_IndexedChunk> _entries;
  final Map<String, int> _df;
  final double _avgDocLen;

  static const double _k1 = 1.5;
  static const double _b = 0.75;

  static FuzzyBm25Index build(List<FuzzySearchDocument> docs) {
    final entries = <_IndexedChunk>[];
    final df = <String, int>{};
    var totalLen = 0;

    for (final doc in docs) {
      final chunks = doc.pages.isEmpty
          ? [(page: 1, text: '${doc.title} ${doc.metadata}')]
          : [
              for (var i = 0; i < doc.pages.length; i++)
                (
                  page: i + 1,
                  text: i == 0
                      ? '${doc.title} ${doc.metadata} ${doc.pages[i]}'
                      : doc.pages[i],
                ),
            ];
      for (final ch in chunks) {
        final rawTokens = TextTokenizer.tokenize(ch.text);
        final tf = <String, int>{};
        for (final tok in rawTokens) {
          final stem = TextTokenizer.stem(tok);
          tf[stem] = (tf[stem] ?? 0) + 1;
        }
        final docLen = rawTokens.length;
        totalLen += docLen;
        for (final term in tf.keys) {
          df[term] = (df[term] ?? 0) + 1;
        }
        entries.add(
          _IndexedChunk(
            documentId: doc.id,
            title: doc.title,
            asnNumber: doc.asnNumber,
            pageNumber: ch.page,
            rawText: ch.text,
            tf: tf,
            length: docLen,
          ),
        );
      }
    }

    final avgLen = entries.isEmpty ? 1.0 : totalLen / entries.length;
    return FuzzyBm25Index._(entries, df, avgLen <= 0 ? 1.0 : avgLen);
  }

  List<FuzzySearchHit> search(String query, {int limit = 8}) {
    final qTokens = TextTokenizer.tokenize(query);
    if (qTokens.isEmpty || _entries.isEmpty) return const [];
    final qStems = qTokens.map(TextTokenizer.stem).toSet();
    final n = _entries.length;
    final hits = <FuzzySearchHit>[];

    for (final entry in _entries) {
      var score = 0.0;
      for (final q in qStems) {
        var tf = entry.tf[q] ?? 0;
        var matchedTerm = q;
        var fuzzyPenalty = 1.0;

        // Fuzzy OCR-typo fallback via Levenshtein distance.
        if (tf == 0 && q.length >= 4) {
          final maxDist = q.length >= 7 ? 2 : 1;
          var bestDist = maxDist + 1;
          for (final cand in entry.tf.keys) {
            if ((cand.length - q.length).abs() > maxDist) continue;
            final d = levenshtein(q, cand);
            if (d <= maxDist && d < bestDist) {
              bestDist = d;
              matchedTerm = cand;
              tf = entry.tf[cand] ?? 0;
            }
          }
          if (bestDist <= maxDist) {
            fuzzyPenalty = bestDist == 1 ? 0.72 : 0.48;
          }
        }

        if (tf > 0) {
          final dfVal = _df[matchedTerm] ?? 1;
          final idf = math.log(1 + ((n - dfVal + 0.5) / (dfVal + 0.5)));
          final denom =
              tf + _k1 * (1 - _b + _b * (entry.length / _avgDocLen));
          score += fuzzyPenalty * idf * ((tf * (_k1 + 1)) / denom);
        }
      }

      // Direct ASN match boost (e.g. "ASN-0042" or "42").
      if (entry.asnNumber != null) {
        final asnStr = entry.asnNumber!.toString();
        if (query.toLowerCase().contains('asn-$asnStr') ||
            query.toLowerCase().contains('asn-${asnStr.padLeft(4, '0')}')) {
          score += 6.0;
        }
      }

      if (score > 0.0) {
        final raw = entry.rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
        final snippet = raw.length > 320 ? '${raw.substring(0, 320)}…' : raw;
        hits.add(
          FuzzySearchHit(
            documentId: entry.documentId,
            title: entry.title,
            asnNumber: entry.asnNumber,
            pageNumber: entry.pageNumber,
            snippet: snippet,
            score: score,
          ),
        );
      }
    }

    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.take(limit).toList();
  }

  /// Standard Wagner–Fischer Levenshtein edit distance.
  static int levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (j) => j);
    var curr = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }
}

class _IndexedChunk {
  const _IndexedChunk({
    required this.documentId,
    required this.title,
    this.asnNumber,
    required this.pageNumber,
    required this.rawText,
    required this.tf,
    required this.length,
  });

  final String documentId;
  final String title;
  final int? asnNumber;
  final int pageNumber;
  final String rawText;
  final Map<String, int> tf;
  final int length;
}
