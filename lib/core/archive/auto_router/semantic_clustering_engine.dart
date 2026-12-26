import 'dart:math' as math;

import 'ai_document_router.dart';
import 'text_tokenizer.dart';

/// How finely semantic auto-grouping splits heterogeneous documents.
enum ClusterGranularity { broad, balanced, detailed }

extension ClusterGranularityX on ClusterGranularity {
  String get labelRu => switch (this) {
    ClusterGranularity.broad => 'Крупные темы',
    ClusterGranularity.balanced => 'Сбалансированно',
    ClusterGranularity.detailed => 'Детально',
  };

  double get cosineThreshold => switch (this) {
    ClusterGranularity.broad => 0.14,
    ClusterGranularity.balanced => 0.22,
    ClusterGranularity.detailed => 0.32,
  };
}

class SemanticClusterDoc {
  const SemanticClusterDoc({
    required this.documentId,
    required this.title,
    this.issuer = '',
    this.docType = 'standard',
    this.category = '',
    this.ocrText = '',
    this.currentFolderPath,
    this.year,
  });

  final String documentId;
  final String title;
  final String issuer;
  final String docType;
  final String category;
  final String ocrText;
  final String? currentFolderPath;
  final int? year;
}

class SemanticCluster {
  const SemanticCluster({
    required this.id,
    required this.folderPath,
    required this.documentIds,
    required this.cohesion,
    required this.reason,
    this.source = 'offline_cluster',
    this.topTerms = const [],
    this.isMisc = false,
  });

  final String id;
  final String folderPath;
  final List<String> documentIds;
  final double cohesion;
  final String reason;
  final String source; // offline_cluster | ai_local | ai_api
  final List<String> topTerms;
  final bool isMisc;

  SemanticCluster copyWith({
    String? folderPath,
    List<String>? documentIds,
    double? cohesion,
    String? reason,
    String? source,
    List<String>? topTerms,
    bool? isMisc,
  }) => SemanticCluster(
    id: id,
    folderPath: folderPath ?? this.folderPath,
    documentIds: documentIds ?? this.documentIds,
    cohesion: cohesion ?? this.cohesion,
    reason: reason ?? this.reason,
    source: source ?? this.source,
    topTerms: topTerms ?? this.topTerms,
    isMisc: isMisc ?? this.isMisc,
  );
}

/// Groups documents by semantic similarity without requiring predefined folders.
///
/// Always produces a clean deterministic offline grouping (TF-IDF + cosine
/// average-linkage agglomerative clustering). When an AI backend is configured,
/// optionally refines cluster names/structure via [AiDocumentRouter], falling
/// back seamlessly to the offline clusters on any failure.
class SemanticClusteringEngine {
  const SemanticClusteringEngine();

  static const _docTypeLabels = <String, String>{
    'prescription': 'Предписания',
    'correspondence': 'Переписка',
    'contract': 'Договоры',
    'recurring': 'Регулярные',
    'standard': 'Документы',
  };

  static const _topicLabels = <String, String>{
    'пожар': 'Пожарная безопасность',
    'мчс': 'МЧС и пожарная безопасность',
    'апс': 'Пожарная безопасность и АПС',
    'соуэ': 'Пожарная безопасность и СОУЭ',
    'аупт': 'Пожарная безопасность и АУПТ',
    'транспорт': 'Транспортная безопасность',
    'ространснадзор': 'Транспортная безопасность',
    'го': 'ГО и ЧС',
    'чс': 'ГО и ЧС',
    'договор': 'Договоры и сделки',
    'акт': 'Акты и закрывающие',
    'упд': 'Счета и УПД',
    'счет': 'Счета и оплаты',
    'бухгалтер': 'Бухгалтерия',
    'налог': 'Налоги и ФНС',
    'фнс': 'Налоги и ФНС',
    'авто': 'Транспорт и авто',
    'осаго': 'Транспорт и страхование',
    'каско': 'Транспорт и страхование',
    'полис': 'Страхование и полисы',
    'недвижим': 'Недвижимость',
    'егрн': 'Недвижимость и Росреестр',
    'росреестр': 'Недвижимость и Росреестр',
    'кадр': 'Кадры и приказы',
    'приказ': 'Приказы и распоряжения',
    'труд': 'Кадры и труд',
    'медиц': 'Медицина и справки',
    'жкх': 'ЖКХ и коммунальные',
    'коммун': 'ЖКХ и коммунальные',
    'довер': 'Доверенности',
    'штраф': 'Штрафы и постановления',
  };

  Future<List<SemanticCluster>> groupDocuments(
    List<SemanticClusterDoc> docs, {
    ClusterGranularity granularity = ClusterGranularity.balanced,
    AiDocumentRouter? aiRouter,
    AiRoutingConfig? aiConfig,
  }) async {
    if (docs.isEmpty) return const [];
    final offline = clusterOffline(docs, granularity: granularity);
    if (aiRouter == null ||
        aiConfig == null ||
        !aiConfig.isEnabled ||
        docs.length < 2) {
      return offline;
    }

    try {
      final docById = {for (final d in docs) d.documentId: d};
      final summaries = docs.length <= 40
          ? [
              for (final d in docs)
                (
                  id: d.documentId,
                  title: d.title,
                  issuer: d.issuer,
                  docType: d.docType,
                  snippet: d.ocrText.length > 260
                      ? d.ocrText.substring(0, 260)
                      : d.ocrText,
                ),
            ]
          : [
              for (final c in offline)
                (
                  id: c.id,
                  title: c.folderPath,
                  issuer: '',
                  docType: 'cluster',
                  snippet: c.documentIds
                      .take(6)
                      .map((id) => docById[id]?.title ?? '')
                      .where((s) => s.isNotEmpty)
                      .join('; '),
                ),
            ];
      final proposed = await aiRouter.proposeSemanticClusters(
        config: aiConfig,
        docs: summaries,
        granularityLabel: granularity.labelRu,
      );
      if (proposed == null || proposed.isEmpty) return offline;
      final source = aiConfig.isLocal ? 'ai_local' : 'ai_api';

      if (docs.length <= 40) {
        final validIds = docById.keys.toSet();
        final assigned = <String>{};
        final out = <SemanticCluster>[];
        var idx = 0;
        for (final g in proposed) {
          final ids = [
            for (final id in g.documentIds)
              if (validIds.contains(id) && assigned.add(id)) id,
          ];
          if (ids.isEmpty) continue;
          final path = g.folderPath.trim().isEmpty
              ? 'Группа ${idx + 1}'
              : g.folderPath
                    .split(RegExp(r'\s*[/\\]+\s*'))
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .join(' / ');
          out.add(
            SemanticCluster(
              id: 'ai_c_${idx++}',
              folderPath: path,
              documentIds: ids,
              cohesion: 0.85,
              reason: g.reason.isEmpty ? 'Смысловая группа ИИ' : g.reason,
              source: source,
            ),
          );
        }
        final remaining = validIds.difference(assigned).toList();
        if (remaining.isNotEmpty) {
          out.add(
            SemanticCluster(
              id: 'ai_misc',
              folderPath: 'Разное / Проверить вручную',
              documentIds: remaining,
              cohesion: 0.0,
              reason: 'Не отнесены к основным темам',
              source: source,
              isMisc: true,
            ),
          );
        }
        if (out.isNotEmpty) return out;
      } else {
        // Large batch (>40 docs): map AI cluster merges/renames back to offline clusters.
        final offlineById = {for (final c in offline) c.id: c};
        final assigned = <String>{};
        final out = <SemanticCluster>[];
        var idx = 0;
        for (final g in proposed) {
          final docIds = <String>[];
          final terms = <String>{};
          for (final cid in g.documentIds) {
            final oc = offlineById[cid];
            if (oc == null || !assigned.add(cid)) continue;
            docIds.addAll(oc.documentIds);
            terms.addAll(oc.topTerms);
          }
          if (docIds.isEmpty) continue;
          out.add(
            SemanticCluster(
              id: 'ai_m_${idx++}',
              folderPath: g.folderPath.trim(),
              documentIds: docIds,
              cohesion: 0.78,
              reason: g.reason.isEmpty ? 'Объединено и названо ИИ' : g.reason,
              source: source,
              topTerms: terms.take(4).toList(),
            ),
          );
        }
        for (final oc in offline) {
          if (!assigned.contains(oc.id)) out.add(oc);
        }
        if (out.isNotEmpty) return out;
      }
    } catch (_) {}
    return offline;
  }

  /// Deterministic pure-Dart TF-IDF + average-linkage agglomerative clustering.
  List<SemanticCluster> clusterOffline(
    List<SemanticClusterDoc> docs, {
    ClusterGranularity granularity = ClusterGranularity.balanced,
  }) {
    if (docs.isEmpty) return const [];
    if (docs.length == 1) {
      final d = docs.first;
      final label = _nameCluster([d], const [], const {});
      return [
        SemanticCluster(
          id: 'c_0',
          folderPath: label,
          documentIds: [d.documentId],
          cohesion: 1.0,
          reason: 'Одиночный документ',
        ),
      ];
    }

    // 1. Tokenize + compute TF.
    final rawCounts = <Map<String, double>>[];
    final df = <String, int>{};
    for (final d in docs) {
      final counts = <String, double>{};
      void add(String text, double w) {
        final tokens = TextTokenizer.tokenize(text);
        for (final t in tokens) {
          counts[t] = (counts[t] ?? 0) + w;
        }
        for (final bg in TextTokenizer.bigrams(tokens)) {
          counts[bg] = (counts[bg] ?? 0) + w * 0.7;
        }
      }

      add(d.title, 3.0);
      add(d.issuer, 2.0);
      add(d.category, 2.0);
      final typeLabel = _docTypeLabels[d.docType];
      if (typeLabel != null && d.docType != 'standard') {
        add(typeLabel, 1.0);
      }
      final ocrSample = d.ocrText.length > 6000
          ? d.ocrText.substring(0, 6000)
          : d.ocrText;
      add(ocrSample, 1.0);
      rawCounts.add(counts);
      for (final term in counts.keys) {
        df[term] = (df[term] ?? 0) + 1;
      }
    }

    // 2. Build L2-normalized TF-IDF vectors.
    final n = docs.length;
    final vectors = <Map<String, double>>[];
    for (final tf in rawCounts) {
      final vec = <String, double>{};
      var normSq = 0.0;
      for (final e in tf.entries) {
        final docFreq = df[e.key] ?? 1;
        final idf = math.log((n + 1.0) / (docFreq + 1.0)) + 1.0;
        final w = (1.0 + math.log(e.value)) * idf;
        vec[e.key] = w;
        normSq += w * w;
      }
      final norm = math.sqrt(normSq);
      if (norm > 0) {
        for (final k in vec.keys.toList()) {
          vec[k] = vec[k]! / norm;
        }
      }
      vectors.add(vec);
    }

    // 3. Precompute pairwise cosine similarity matrix.
    final sim = List<List<double>>.generate(
      n,
      (i) => List<double>.filled(n, 0.0),
    );
    for (var i = 0; i < n; i++) {
      sim[i][i] = 1.0;
      final vi = vectors[i];
      for (var j = i + 1; j < n; j++) {
        final vj = vectors[j];
        var dot = 0.0;
        final smaller = vi.length <= vj.length ? vi : vj;
        final larger = vi.length <= vj.length ? vj : vi;
        for (final e in smaller.entries) {
          final other = larger[e.key];
          if (other != null) dot += e.value * other;
        }
        // Subtle boost when two docs share the same non-empty normalized issuer.
        final ia = TextTokenizer.normalize(docs[i].issuer);
        final ib = TextTokenizer.normalize(docs[j].issuer);
        if (ia.length >= 3 && ia == ib) {
          dot = (dot + 0.12).clamp(0.0, 1.0);
        }
        sim[i][j] = dot;
        sim[j][i] = dot;
      }
    }

    // 4. Average-linkage agglomerative clustering.
    final threshold = granularity.cosineThreshold;
    final clusters = <List<int>>[
      for (var i = 0; i < n; i++) [i],
    ];
    while (clusters.length > 1) {
      var bestI = -1;
      var bestJ = -1;
      var bestSim = -1.0;
      for (var i = 0; i < clusters.length; i++) {
        for (var j = i + 1; j < clusters.length; j++) {
          var sum = 0.0;
          var count = 0;
          for (final a in clusters[i]) {
            for (final b in clusters[j]) {
              sum += sim[a][b];
              count++;
            }
          }
          final avg = count > 0 ? sum / count : 0.0;
          if (avg > bestSim) {
            bestSim = avg;
            bestI = i;
            bestJ = j;
          }
        }
      }
      if (bestI < 0 || bestSim < threshold) break;
      clusters[bestI].addAll(clusters[bestJ]);
      clusters.removeAt(bestJ);
    }

    // 5. Name clusters and gather singletons into Misc when >= 4 docs total.
    final grouped = <SemanticCluster>[];
    final miscIndices = <int>[];
    final useMiscBucket = n >= 4 && clusters.any((c) => c.length >= 2);

    var idx = 0;
    for (final members in clusters) {
      if (useMiscBucket && members.length == 1) {
        miscIndices.addAll(members);
        continue;
      }
      final memberDocs = [for (final i in members) docs[i]];
      final agg = <String, double>{};
      for (final i in members) {
        for (final e in vectors[i].entries) {
          if (e.key.contains(' ')) continue;
          agg[e.key] = (agg[e.key] ?? 0) + e.value;
        }
      }
      final sortedTerms = agg.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final topTerms = sortedTerms.take(4).map((e) => e.key).toList();
      final cohesion = _avgCohesion(members, sim);
      final name = _nameCluster(memberDocs, topTerms, df);
      final reason = topTerms.isEmpty
          ? 'Сгруппировано по типу документа'
          : 'Общие темы: ${topTerms.take(3).join(', ')}';
      grouped.add(
        SemanticCluster(
          id: 'c_${idx++}',
          folderPath: name,
          documentIds: [for (final d in memberDocs) d.documentId],
          cohesion: cohesion,
          reason: reason,
          topTerms: topTerms,
        ),
      );
    }
    grouped.sort((a, b) => b.documentIds.length.compareTo(a.documentIds.length));

    if (miscIndices.isNotEmpty) {
      grouped.add(
        SemanticCluster(
          id: 'c_misc',
          folderPath: 'Разное / Проверить вручную',
          documentIds: [for (final i in miscIndices) docs[i].documentId],
          cohesion: 0.0,
          reason: 'Одиночные документы без близкой группы',
          isMisc: true,
        ),
      );
    }
    return grouped;
  }

  static double _avgCohesion(List<int> members, List<List<double>> sim) {
    if (members.length <= 1) return 1.0;
    var sum = 0.0;
    var count = 0;
    for (var i = 0; i < members.length; i++) {
      for (var j = i + 1; j < members.length; j++) {
        sum += sim[members[i]][members[j]];
        count++;
      }
    }
    return count == 0 ? 1.0 : (sum / count).clamp(0.0, 1.0);
  }

  String _nameCluster(
    List<SemanticClusterDoc> members,
    List<String> topTerms,
    Map<String, int> df,
  ) {
    // 1. Dominant semantic topic from stemmed keywords.
    String? topic;
    for (final term in topTerms) {
      for (final e in _topicLabels.entries) {
        if (term.startsWith(e.key) || e.key.startsWith(term)) {
          topic = e.value;
          break;
        }
      }
      if (topic != null) break;
    }

    // 2. Dominant non-empty issuer (when >= 60% of cluster shares it).
    final issuerCounts = <String, (String, int)>{};
    for (final m in members) {
      final raw = m.issuer.trim();
      if (raw.length < 3) continue;
      final norm = TextTokenizer.normalize(raw);
      final prev = issuerCounts[norm];
      issuerCounts[norm] = (prev?.$1 ?? raw, (prev?.$2 ?? 0) + 1);
    }
    String? dominantIssuer;
    if (issuerCounts.isNotEmpty) {
      final best = issuerCounts.values.toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      if (best.first.$2 >= 2 && best.first.$2 / members.length >= 0.6) {
        dominantIssuer = best.first.$1.length > 36
            ? best.first.$1.substring(0, 36).trim()
            : best.first.$1;
      }
    }

    // 3. Dominant docType label.
    final typeCounts = <String, int>{};
    for (final m in members) {
      typeCounts[m.docType] = (typeCounts[m.docType] ?? 0) + 1;
    }
    final bestType = typeCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final typeLabel = _docTypeLabels[bestType.first.key] ?? 'Документы';

    final base = topic ?? (topTerms.isNotEmpty ? _capitalize(topTerms.first) : typeLabel);
    if (dominantIssuer != null && !base.toLowerCase().contains(dominantIssuer.toLowerCase())) {
      return '$base / $dominantIssuer';
    }
    return base;
  }

  static String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }
}
