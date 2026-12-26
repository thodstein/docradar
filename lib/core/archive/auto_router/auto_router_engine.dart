import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../../utils/dr_date.dart';
import '../../database/app_database.dart';
import '../../../data/models.dart';
import '../../../features/archive/data/archive_repository.dart';
import '../../../features/archive/data/routing_repository.dart';
import '../../../features/archive/domain/folder_set.dart';
import '../../../features/archive/domain/routing_decision.dart';
import '../auto_router/ai_document_router.dart';
import '../auto_router/local_classifier.dart';
import '../auto_router/rules_evaluator.dart';
import '../auto_router/semantic_clustering_engine.dart';
import '../auto_router/text_tokenizer.dart';

/// Facade for OCR/post-import and batch auto-sorting:
/// Level 1 hard rules → Level 2 keyword taxonomy → Level 3 local TF-IDF.
/// Pure offline; every mutation ticks the HLC changelog via repositories.
class AutoRouterEngine {
  AutoRouterEngine({
    required this.archive,
    required this.routing,
    RulesEvaluator rulesEvaluator = const RulesEvaluator(),
    LocalClassifier classifier = const LocalClassifier(),
    AiDocumentRouter? aiRouter,
    AiRoutingConfig Function()? aiConfigProvider,
    double highThreshold = highConfidenceThreshold,
    double mediumThreshold = mediumConfidenceThreshold,
    DateTime Function()? now,
    Uuid? uuid,
    this.isWorkspaceAccessible,
  }) : _rules = rulesEvaluator,
       _classifier = classifier,
       _aiRouter = aiRouter,
       _aiConfigProvider = aiConfigProvider,
       _now = now ?? DateTime.now,
       _uuid = uuid ?? const Uuid(),
       highThreshold = highThreshold.clamp(0.50, 0.99),
       mediumThreshold = mediumThreshold.clamp(
         0.20,
         (highThreshold.clamp(0.50, 0.99) - 0.05).clamp(0.20, 0.79),
       );

  final ArchiveRepository archive;
  final RoutingRepository routing;
  final RulesEvaluator _rules;
  final LocalClassifier _classifier;
  final AiDocumentRouter? _aiRouter;
  final AiRoutingConfig Function()? _aiConfigProvider;
  final DateTime Function() _now;
  final Uuid _uuid;

  /// Privacy gate: locked private workspaces are skipped by classification and
  /// Batch Undo, so hidden documents are never moved or revealed.
  final bool Function(String workspaceId)? isWorkspaceAccessible;

  /// Thresholds from TZ §3.3 (configurable from Settings).
  static const double highConfidenceThreshold = 0.80;
  static const double mediumConfidenceThreshold = 0.50;
  double highThreshold;
  double mediumThreshold;

  /// Last batch produced by an automatic (high-confidence) routing pass, for
  /// one-click Undo from the Archive/Rules screens.
  String? lastAutoBatchId;

  void configureThresholds({required double high, required double medium}) {
    highThreshold = high.clamp(0.50, 0.99);
    mediumThreshold = medium.clamp(
      0.20,
      (highThreshold - 0.05).clamp(0.20, 0.79),
    );
  }

  Future<RoutingDecision?> classifyDocument(
    String documentId, {
    String? ocrText,
  }) async {
    final repo = archive.repo;
    final view = await repo.loadView(documentId);
    if (view == null ||
        view.doc.isDeleted == 1 ||
        view.doc.isLocked == 1 ||
        (isWorkspaceAccessible != null &&
            !isWorkspaceAccessible!(view.doc.workspaceId))) {
      return null;
    }
    final text = ocrText ?? await _ocrTextFor(view);
    final input = await _inputFor(view, text);

    final rules = await routing.rules(
      workspaceId: view.doc.workspaceId,
      includeDisabled: false,
    );
    final evaluated = _rules.evaluate(rules, input);
    if (evaluated != null) {
      final matchedRule = evaluated.rule;
      var resolvedPath = '';
      String? targetFolderId = evaluated.targetFolderId;
      if ((evaluated.targetPathTemplate ?? '').trim().isNotEmpty) {
        final segments = RulesEvaluator.templateSegments(
          evaluated.targetPathTemplate!,
          input,
          now: _now(),
        );
        resolvedPath = segments.join(' / ');
        final existing = await _findFolderIdByPath(
          view.doc.workspaceId,
          segments,
        );
        targetFolderId = existing ?? targetFolderId;
      } else if (targetFolderId != null) {
        final folders = await archive.allFolders();
        final byId = {for (final f in folders) f.id: f};
        final target = byId[targetFolderId];
        if (target == null ||
            target.workspaceId != view.doc.workspaceId ||
            target.isDeleted == 1) {
          targetFolderId = null;
        } else {
          resolvedPath = _pathOf(folders, targetFolderId) ?? '';
        }
      }
      if (targetFolderId != null) {
        final f = await archive.folderById(targetFolderId);
        if (f == null ||
            f.isDeleted == 1 ||
            f.workspaceId != view.doc.workspaceId) {
          targetFolderId = null;
        }
      }
      final minConf = matchedRule.minConfidence.clamp(0.0, 1.0);
      // Rules default to 1.0 confidence. Lowering min_confidence below the
      // global auto threshold turns the rule into a suggestion-only rule.
      final confidence = minConf < highThreshold ? minConf : 1.0;
      return RoutingDecision(
        documentId: documentId,
        targetFolderId: targetFolderId,
        resolvedPath: resolvedPath,
        confidence: confidence,
        source: 'rule',
        reason: evaluated.reason,
        matchedRuleId: matchedRule.id,
        autoActions: evaluated.autoActions,
      );
    }

    final folders = await archive.allFolders();
    final workspaceFolders = folders
        .where((f) => f.workspaceId == view.doc.workspaceId && f.isDeleted == 0)
        .toList();
    if (workspaceFolders.isEmpty) return null;
    final folderIds = workspaceFolders.map((f) => f.id).toSet();
    final parentByFolderId = {for (final f in workspaceFolders) f.id: f.parentId};
    final folderNamesById = {for (final f in workspaceFolders) f.id: f.name};
    final terms = await routing.terms(folderIds: folderIds);
    final counts = TextTokenizer.documentTermCounts(
      title: view.doc.title,
      issuer: view.doc.issuer ?? '',
      ownerName: view.doc.ownerName ?? '',
      ocrText: text,
    );
    RoutingDecision? offlineDecision;
    if (terms.isNotEmpty && counts.isNotEmpty) {
      final ranked = _classifier.rank(
        docTermCounts: counts,
        terms: terms,
        folderIds: folderIds,
        parentByFolderId: parentByFolderId,
        folderNamesById: folderNamesById,
        limit: 3,
      );
      if (ranked.isNotEmpty) {
        final top = ranked.first;
        final alts = [
          for (final alt in ranked.skip(1))
            RoutingAlternative(
              folderId: alt.folderId,
              resolvedPath: _pathOf(folders, alt.folderId) ?? '',
              confidence: alt.confidence.clamp(0.0, 0.95),
              source: alt.source,
            ),
        ];
        offlineDecision = RoutingDecision(
          documentId: documentId,
          targetFolderId: top.folderId,
          resolvedPath: _pathOf(folders, top.folderId) ?? '',
          confidence: top.confidence.clamp(0.0, 0.95),
          source: top.source,
          reason: top.reason,
          alternatives: alts,
        );
      }
    }

    // Level 4: Optional Local AI (Ollama/LM Studio/llama.cpp) or Custom HTTPS API.
    final aiRouter = _aiRouter;
    final aiConfig = _aiConfigProvider?.call();
    final shouldTryAi =
        aiRouter != null &&
        aiConfig != null &&
        aiConfig.isEnabled &&
        (!aiConfig.onlyFallback ||
            offlineDecision == null ||
            offlineDecision.confidence < highThreshold);
    if (shouldTryAi) {
      final aiOptions = [
        for (final f in workspaceFolders)
          AiFolderOption(id: f.id, path: _pathOf(folders, f.id) ?? f.name),
      ];
      final aiDecision = await aiRouter.classify(
        config: aiConfig,
        documentId: documentId,
        title: view.doc.title,
        issuer: view.doc.issuer ?? '',
        docType: view.doc.docType,
        filename: input.originalFilename,
        ocrText: text,
        folders: aiOptions,
      );
      if (aiDecision != null &&
          (offlineDecision == null ||
              aiDecision.confidence >= offlineDecision.confidence ||
              offlineDecision.confidence < mediumThreshold)) {
        final alts = <RoutingAlternative>[
          if (offlineDecision?.targetFolderId != null &&
              offlineDecision!.targetFolderId != aiDecision.targetFolderId)
            RoutingAlternative(
              folderId: offlineDecision.targetFolderId!,
              resolvedPath: offlineDecision.resolvedPath,
              confidence: offlineDecision.confidence,
              source: offlineDecision.source,
            ),
          ...aiDecision.alternatives,
        ].take(3).toList();
        return RoutingDecision(
          documentId: aiDecision.documentId,
          targetFolderId: aiDecision.targetFolderId,
          resolvedPath: aiDecision.resolvedPath,
          confidence: aiDecision.confidence,
          source: aiDecision.source,
          reason: aiDecision.reason,
          autoActions: aiDecision.autoActions,
          alternatives: alts,
        );
      }
    }
    return offlineDecision;
  }

  /// Classifies a single document strictly against a user-defined [FolderSet].
  Future<RoutingDecision?> classifyAgainstFolderSet(
    String documentId,
    FolderSet folderSet, {
    String? ocrText,
  }) async {
    if (folderSet.entries.isEmpty) return null;
    final repo = archive.repo;
    final view = await repo.loadView(documentId);
    if (view == null ||
        view.doc.isDeleted == 1 ||
        view.doc.isLocked == 1 ||
        (isWorkspaceAccessible != null &&
            !isWorkspaceAccessible!(view.doc.workspaceId))) {
      return null;
    }
    final text = ocrText ?? await _ocrTextFor(view);
    final input = await _inputFor(view, text);
    final counts = TextTokenizer.documentTermCounts(
      title: input.title,
      issuer: input.issuer,
      ownerName: input.ownerName,
      ocrText: input.ocrText,
    );
    final existingFolders = await archive.allFolders();
    final tree = await archive.tree();
    final existingByPath = <String, String>{};
    for (final f in existingFolders) {
      if (f.isDeleted != 0 || f.workspaceId != view.doc.workspaceId) continue;
      final path = tree.pathOf(f.id);
      if (path != null && path.isNotEmpty) {
        existingByPath[path.toLowerCase()] = f.id;
      }
    }

    final synthTerms = <ClassifierTerm>[];
    final pathByKey = <String, FolderSetEntry>{};
    final namesByKey = <String, String>{};
    for (var i = 0; i < folderSet.entries.length; i++) {
      final entry = folderSet.entries[i];
      if (entry.segments.isEmpty) continue;
      final key = 'set:$i';
      pathByKey[key] = entry;
      namesByKey[key] = entry.segments.last;
      final hints = TextTokenizer.expandFolderHintTerms(
        entry.normalizedPath,
        description: entry.description,
        keywords: entry.keywords,
      );
      for (final h in hints.entries) {
        synthTerms.add(
          ClassifierTerm(folderId: key, term: h.key, manualWeight: h.value),
        );
      }
    }
    final ranked = _classifier.rank(
      docTermCounts: counts,
      terms: synthTerms,
      folderIds: pathByKey.keys,
      folderNamesById: namesByKey,
      limit: 3,
    );
    final bestOffline = ranked.isEmpty ? null : ranked.first;

    // Optional Level 4 AI against the custom folder set (passes descriptions!).
    final aiRouter = _aiRouter;
    final aiConfig = _aiConfigProvider?.call();
    if (aiRouter != null &&
        aiConfig != null &&
        aiConfig.isEnabled &&
        (!aiConfig.onlyFallback ||
            bestOffline == null ||
            bestOffline.confidence < highThreshold)) {
      final options = [
        for (final e in pathByKey.entries)
          AiFolderOption(
            id: e.key,
            path: e.value.normalizedPath,
            description: e.value.description,
          ),
      ];
      final aiDecision = await aiRouter.classify(
        config: aiConfig,
        documentId: documentId,
        title: input.title,
        issuer: input.issuer,
        docType: input.docType,
        filename: input.originalFilename,
        ocrText: input.ocrText,
        folders: options,
      );
      if (aiDecision != null && pathByKey.containsKey(aiDecision.targetFolderId)) {
        final chosen = pathByKey[aiDecision.targetFolderId]!;
        final realId = existingByPath[chosen.normalizedPath.toLowerCase()];
        return RoutingDecision(
          documentId: documentId,
          targetFolderId: realId,
          resolvedPath: chosen.normalizedPath,
          confidence: aiDecision.confidence,
          source: aiDecision.source,
          reason: '${aiDecision.reason} (сет «${folderSet.name}»)',
          autoActions: {...chosen.actions, ...aiDecision.autoActions},
          alternatives: [
            for (final s in ranked)
              if (pathByKey.containsKey(s.folderId))
                RoutingAlternative(
                  folderId:
                      existingByPath[pathByKey[s.folderId]!
                          .normalizedPath
                          .toLowerCase()] ??
                      s.folderId,
                  resolvedPath: pathByKey[s.folderId]!.normalizedPath,
                  confidence: s.confidence,
                  source: s.source,
                ),
          ],
        );
      }
    }

    if (bestOffline == null) return null;
    final chosen = pathByKey[bestOffline.folderId]!;
    final realId = existingByPath[chosen.normalizedPath.toLowerCase()];
    return RoutingDecision(
      documentId: documentId,
      targetFolderId: realId,
      resolvedPath: chosen.normalizedPath,
      confidence: bestOffline.confidence,
      source: bestOffline.source,
      reason: '${bestOffline.reason} (сет «${folderSet.name}»)',
      autoActions: chosen.actions,
      alternatives: [
        for (final s in ranked.skip(1))
          if (pathByKey.containsKey(s.folderId))
            RoutingAlternative(
              folderId:
                  existingByPath[pathByKey[s.folderId]!
                      .normalizedPath
                      .toLowerCase()] ??
                  s.folderId,
              resolvedPath: pathByKey[s.folderId]!.normalizedPath,
              confidence: s.confidence,
              source: s.source,
            ),
      ],
    );
  }

  Future<List<RoutingDecision>> previewBatchSort(
    List<String> documentIds, {
    bool onlyInbox = false,
    FolderSet? folderSet,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final targets = <String>[];
    for (final id in documentIds) {
      if (onlyInbox) {
        final v = await archive.repo.loadView(id);
        if (v == null || !v.isInbox) continue;
      }
      targets.add(id);
    }
    final out = <RoutingDecision>[];
    for (var i = 0; i < targets.length; i++) {
      if (isCancelled?.call() == true) break;
      final id = targets[i];
      final d = folderSet != null
          ? await classifyAgainstFolderSet(id, folderSet)
          : await classifyDocument(id);
      if (d != null) out.add(d);
      onProgress?.call(i + 1, targets.length);
    }
    return out;
  }

  /// Groups documents semantically without requiring predefined folders.
  Future<List<SemanticCluster>> previewSemanticGrouping(
    List<String> documentIds, {
    bool onlyInbox = false,
    ClusterGranularity granularity = ClusterGranularity.balanced,
    bool useAi = true,
  }) async {
    final docs = <SemanticClusterDoc>[];
    final tree = await archive.tree();
    for (final id in documentIds) {
      final view = await archive.repo.loadView(id);
      if (view == null ||
          view.doc.isDeleted == 1 ||
          view.doc.isLocked == 1 ||
          (isWorkspaceAccessible != null &&
              !isWorkspaceAccessible!(view.doc.workspaceId))) {
        continue;
      }
      if (onlyInbox && !view.isInbox) continue;
      final ocrText = await _ocrTextFor(view);
      final currentPath = view.doc.folderId == null
          ? null
          : tree.pathOf(view.doc.folderId!);
      final year = msToDate(view.doc.issueDate)?.year;
      docs.add(
        SemanticClusterDoc(
          documentId: view.id,
          title: view.doc.title,
          issuer: view.doc.issuer ?? '',
          docType: view.doc.docType,
          category: view.doc.category ?? '',
          ocrText: ocrText,
          currentFolderPath: currentPath,
          year: year,
        ),
      );
    }
    const engine = SemanticClusteringEngine();
    return engine.groupDocuments(
      docs,
      granularity: granularity,
      aiRouter: useAi ? _aiRouter : null,
      aiConfig: useAi ? _aiConfigProvider?.call() : null,
    );
  }

  /// Applies approved semantic clusters as a single Undo-capable batch.
  Future<String?> applySemanticGrouping(List<SemanticCluster> clusters) async {
    final decisions = <RoutingDecision>[];
    for (final c in clusters) {
      final path = c.folderPath.trim();
      if (path.isEmpty || c.documentIds.isEmpty) continue;
      for (final docId in c.documentIds) {
        decisions.add(
          RoutingDecision(
            documentId: docId,
            targetFolderId: null,
            resolvedPath: path,
            confidence: c.cohesion > 0 ? c.cohesion : 0.7,
            source: c.source,
            reason: c.reason,
          ),
        );
      }
    }
    if (decisions.isEmpty) return null;
    return applyBatchSort(decisions, confirmed: true, learn: true, auto: false);
  }

  /// Applies approved decisions as one journaled batch. With `confirmed=false`
  /// this is a high-confidence automatic pass (`routing_confirmed = 0`).
  Future<String?> applyBatchSort(
    List<RoutingDecision> approvedDecisions, {
    bool confirmed = true,
    bool learn = true,
    bool auto = false,
  }) async {
    final repo = archive.repo;
    final moves = <Map<String, dynamic>>[];
    for (final decision in approvedDecisions) {
      final view = await repo.loadView(decision.documentId);
      if (view == null ||
          view.doc.isDeleted == 1 ||
          view.doc.isLocked == 1 ||
          (isWorkspaceAccessible != null &&
              !isWorkspaceAccessible!(view.doc.workspaceId))) {
        continue;
      }
      final actions = decision.autoActions;
      var folderId = decision.targetFolderId;
      if (folderId != null) {
        final f = await archive.folderById(folderId);
        if (f == null ||
            f.isDeleted == 1 ||
            f.workspaceId != view.doc.workspaceId) {
          folderId = null;
        }
      }
      if (folderId == null) {
        final segments = decision.resolvedPath
            .split(RegExp(r'\s*/\s*'))
            .where((e) => e.trim().isNotEmpty)
            .toList();
        if (segments.isNotEmpty) {
          folderId = await archive.ensureFolderPath(
            segments,
            workspaceId: view.doc.workspaceId,
          );
        }
      }
      final hasActions = _hasAutoActions(actions);
      if (folderId == null && !hasActions) continue;
      final oldFolderId = view.doc.folderId;
      final oldIsArchived = view.doc.isArchived;
      final oldArchivedAt = view.doc.archivedAt;
      final archivedAction = actions['is_archived'];
      final archived = archivedAction is bool ? archivedAction : null;
      if (folderId != null) {
        await archive.moveDocumentToFolder(
          decision.documentId,
          folderId,
          archived: archived,
          auditEvent: auto ? 'auto_routed' : 'routed',
        );
      } else if (archived != null) {
        // Action-only rules (tags/category/archive without a target folder)
        // still work; keep the document in its current folder.
        await archive.moveDocumentToFolder(
          decision.documentId,
          view.doc.folderId,
          archived: archived,
          auditEvent: auto ? 'auto_routed' : 'routed',
        );
      }

      final oldCustomJson = view.doc.customFieldsJson;
      final customMap = _decodeJsonMap(oldCustomJson);
      final hadSuggestion = customMap.keys.any(
        (k) => k.startsWith('routing_suggestion_'),
      );
      if (hadSuggestion) _clearSuggestionFields(customMap);
      final patch = DocumentsCompanion(
        customFieldsJson: hadSuggestion
            ? d.Value(jsonEncode(customMap))
            : const d.Value.absent(),
        autoRoutedRuleId: d.Value(decision.matchedRuleId ?? decision.source),
        routingConfidence: d.Value(decision.confidence.clamp(0.0, 1.0)),
        routingConfirmed: d.Value(confirmed ? 1 : 0),
        docType: actions['doc_type'] is String
            ? d.Value(actions['doc_type'] as String)
            : const d.Value.absent(),
        category:
            actions['category'] is String &&
                (actions['category'] as String).trim().isNotEmpty
            ? d.Value((actions['category'] as String).trim())
            : const d.Value.absent(),
        bufferDaysJson: actions['buffer_days'] is List
            ? d.Value(
                jsonEncode(
                  (actions['buffer_days'] as List)
                      .map((e) => int.tryParse(e.toString()) ?? 0)
                      .where((e) => e > 0)
                      .toList(),
                ),
              )
            : const d.Value.absent(),
        retentionUntil: actions['retention_years'] is num
            ? d.Value(
                dateToMs(
                  DateTime(
                    _now().year + (actions['retention_years'] as num).toInt(),
                    _now().month,
                    _now().day,
                  ),
                ),
              )
            : const d.Value.absent(),
      );
      await repo.patchDocument(
        decision.documentId,
        patch,
        auditEvent: auto ? 'auto_route_actions' : 'route_actions',
      );
      final actionTags = actions['tags'];
      if (actionTags is List && actionTags.isNotEmpty) {
        final names = <String>{
          ...view.tags.map((t) => t.name),
          ...actionTags.map((e) => e.toString().replaceAll('#', '')),
        };
        await repo.setDocumentTags(decision.documentId, names.toList());
      }
      if (learn && folderId != null) {
        final input = await _inputFor(view, await _ocrTextFor(view));
        final counts = TextTokenizer.documentTermCounts(
          title: input.title,
          issuer: input.issuer,
          ownerName: input.ownerName,
          ocrText: input.ocrText,
        );
        await routing.learnDocumentTerms(folderId, counts, sign: 1);
      }
      moves.add({
        'doc_id': decision.documentId,
        'old_folder_id': oldFolderId,
        'old_is_archived': oldIsArchived,
        'old_archived_at': oldArchivedAt,
        'old_status_override': view.doc.statusOverride,
        'to_folder_id': folderId ?? oldFolderId,
        'old_resolved_path': decision.resolvedPath,
        'old_doc_type': view.doc.docType,
        'old_category': view.doc.category,
        'old_buffer_days_json': view.doc.bufferDaysJson,
        'old_retention_until': view.doc.retentionUntil,
        'old_routing_confirmed': view.doc.routingConfirmed,
        'old_routing_confidence': view.doc.routingConfidence,
        'old_auto_routed_rule_id': view.doc.autoRoutedRuleId,
        'old_custom_fields_json': oldCustomJson,
        'old_tags': view.tags.map((t) => t.name).toList(),
        if (learn && folderId != null) 'learned_folder_id': folderId,
        if (folderId == null) 'action_only': true,
      });
    }
    if (moves.isEmpty) return null;
    final batchId = _uuid.v4();
    if (moves.isNotEmpty) {
      if (auto) lastAutoBatchId = batchId;
      final now = _now().millisecondsSinceEpoch;
      final hlc = repo.clock.tick();
      final description =
          '${auto ? 'Автосортировка' : 'Сортировка'} (${moves.length} док.)';
      await repo.db
          .into(repo.db.routingBatches)
          .insert(
            RoutingBatchesCompanion.insert(
              id: batchId,
              description: description,
              movesJson: jsonEncode(moves),
              createdAt: now,
              hlcUpdatedAt: hlc,
              originDeviceId: repo.deviceId,
            ),
          );
      await repo.logSyncChange(
        'routing_batch',
        batchId,
        table: 'routing_batches',
        pk: ['id'],
        pkValues: [batchId],
      );
    }
    return batchId;
  }

  Future<void> undoBatchSort(String batchId) async {
    final repo = archive.repo;
    final row = await (repo.db.select(
      repo.db.routingBatches,
    )..where((t) => t.id.equals(batchId))).getSingleOrNull();
    if (row == null || row.isReverted == 1) return;
    final decoded = jsonDecode(row.movesJson);
    final moves = decoded is List ? decoded.whereType<Map>() : const <Map>[];
    for (final raw in moves.toList().reversed) {
      final m = raw.cast<String, dynamic>();
      final docId = m['doc_id']?.toString();
      if (docId == null || docId.isEmpty) continue;
      final doc = await (repo.db.select(
        repo.db.documents,
      )..where((t) => t.id.equals(docId))).getSingleOrNull();
      if (doc == null ||
          doc.isLocked == 1 ||
          (isWorkspaceAccessible != null &&
              !isWorkspaceAccessible!(doc.workspaceId))) {
        continue;
      }
      await repo.patchDocument(
        docId,
        DocumentsCompanion(
          folderId: d.Value(m['old_folder_id']?.toString()),
          isArchived: d.Value((m['old_is_archived'] as num?)?.toInt() ?? 0),
          archivedAt: d.Value((m['old_archived_at'] as num?)?.toInt()),
          statusOverride: d.Value(m['old_status_override']?.toString()),
          routingConfirmed: m.containsKey('old_routing_confirmed')
              ? d.Value((m['old_routing_confirmed'] as num?)?.toInt() ?? 1)
              : const d.Value(1),
          routingConfidence: m.containsKey('old_routing_confidence')
              ? d.Value((m['old_routing_confidence'] as num?)?.toDouble())
              : const d.Value.absent(),
          autoRoutedRuleId: m.containsKey('old_auto_routed_rule_id')
              ? d.Value(m['old_auto_routed_rule_id']?.toString())
              : const d.Value.absent(),
          docType: m['old_doc_type'] is String
              ? d.Value(m['old_doc_type'] as String)
              : const d.Value.absent(),
          category: m.containsKey('old_category')
              ? d.Value(m['old_category']?.toString())
              : const d.Value.absent(),
          bufferDaysJson: m['old_buffer_days_json'] is String
              ? d.Value(m['old_buffer_days_json'] as String)
              : const d.Value.absent(),
          retentionUntil: m.containsKey('old_retention_until')
              ? d.Value((m['old_retention_until'] as num?)?.toInt())
              : const d.Value.absent(),
          customFieldsJson: m.containsKey('old_custom_fields_json')
              ? d.Value((m['old_custom_fields_json'] ?? '{}').toString())
              : const d.Value.absent(),
        ),
        auditEvent: 'routing_undone',
        auditPayload: {'batch_id': batchId},
      );
      if (m['old_tags'] is List) {
        final tags = (m['old_tags'] as List)
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        await repo.setDocumentTags(docId, tags, silent: true);
      }
      final learnedFolder = m['learned_folder_id']?.toString();
      if (learnedFolder != null && learnedFolder.isNotEmpty) {
        try {
          final view = await repo.loadView(docId);
          if (view != null) {
            final counts = TextTokenizer.documentTermCounts(
              title: view.doc.title,
              issuer: view.doc.issuer ?? '',
              ownerName: view.doc.ownerName ?? '',
              ocrText: await _ocrTextFor(view),
            );
            await routing.learnDocumentTerms(learnedFolder, counts, sign: -1);
          }
        } catch (_) {}
      }
    }
    await (repo.db.update(
      repo.db.routingBatches,
    )..where((t) => t.id.equals(batchId))).write(
      RoutingBatchesCompanion(
        isReverted: const d.Value(1),
        hlcUpdatedAt: d.Value(repo.clock.tick()),
        originDeviceId: d.Value(repo.deviceId),
      ),
    );
    await repo.logSyncChange(
      'routing_batch',
      batchId,
      table: 'routing_batches',
      pk: ['id'],
      pkValues: [batchId],
    );
  }

  /// Dismisses a stored suggestion without moving the document and applies a
  /// small negative signal to the suggested folder's learned terms.
  Future<void> dismissRoutingSuggestion(String documentId) async {
    final repo = archive.repo;
    final view = await repo.loadView(documentId);
    if (view == null ||
        view.doc.isLocked == 1 ||
        (isWorkspaceAccessible != null &&
            !isWorkspaceAccessible!(view.doc.workspaceId))) {
      return;
    }
    final custom = Map<String, dynamic>.from(
      _decodeJsonMap(view.doc.customFieldsJson),
    );
    final hadSuggestion = custom.keys.any(
      (k) => k.startsWith('routing_suggestion_'),
    );
    final suggestedRaw = custom.remove('routing_suggestion_folder_id');
    _clearSuggestionFields(custom);
    final suggested = suggestedRaw?.toString();
    if (!hadSuggestion && view.doc.routingConfirmed == 1) return;
    if (suggested != null && suggested.isNotEmpty) {
      final folder = await archive.folderById(suggested);
      if (folder != null &&
          folder.isDeleted == 0 &&
          folder.workspaceId == view.doc.workspaceId) {
        final counts = TextTokenizer.documentTermCounts(
          title: view.doc.title,
          issuer: view.doc.issuer ?? '',
          ownerName: view.doc.ownerName ?? '',
          ocrText: await _ocrTextFor(view),
        );
        await routing.learnDocumentTerms(suggested, counts, sign: -1);
      }
    }
    await repo.patchDocument(
      documentId,
      DocumentsCompanion(
        customFieldsJson: d.Value(jsonEncode(custom)),
        routingConfirmed: const d.Value(1),
      ),
      auditEvent: 'routing_suggestion_dismissed',
      auditPayload: {'folder_id': suggested},
    );
  }

  static void _clearSuggestionFields(Map<String, dynamic> custom) {
    custom.removeWhere((k, _) => k.startsWith('routing_suggestion_'));
  }

  /// Records a manual folder transfer / accepted suggestion and trains terms.
  /// Passing a null/empty [chosenFolderId] accepts action-only suggestions:
  /// their `autoActions` are applied without moving the document.
  Future<void> recordUserFeedback({
    required String documentId,
    String? chosenFolderId,
    String? rejectedFolderId,
  }) async {
    final repo = archive.repo;
    final view = await repo.loadView(documentId);
    if (view == null ||
        view.doc.isLocked == 1 ||
        (isWorkspaceAccessible != null &&
            !isWorkspaceAccessible!(view.doc.workspaceId))) {
      return;
    }
    final hasFolder = chosenFolderId != null && chosenFolderId.isNotEmpty;
    String? rejected;
    if (hasFolder) {
      final chosen = await archive.folderById(chosenFolderId);
      if (chosen == null || chosen.isDeleted == 1) {
        throw const ArchiveException('Выбранная папка не найдена.');
      }
      if (chosen.workspaceId != view.doc.workspaceId) {
        throw const ArchiveException(
          'Папка принадлежит другому пространству — перенос невозможен.',
        );
      }
      if (rejectedFolderId != null &&
          rejectedFolderId.isNotEmpty &&
          rejectedFolderId != chosenFolderId) {
        final rejectedFolder = await archive.folderById(rejectedFolderId);
        if (rejectedFolder != null &&
            rejectedFolder.isDeleted == 0 &&
            rejectedFolder.workspaceId == view.doc.workspaceId) {
          rejected = rejectedFolderId;
        }
      }
    }
    final custom = Map<String, dynamic>.from(
      _decodeJsonMap(view.doc.customFieldsJson),
    );
    final parsedActions = _decodeJsonMap(
      custom['routing_suggestion_actions_json']?.toString(),
    );
    final actions = Map<String, dynamic>.from(parsedActions);
    final counts = hasFolder
        ? TextTokenizer.documentTermCounts(
            title: view.doc.title,
            issuer: view.doc.issuer ?? '',
            ownerName: view.doc.ownerName ?? '',
            ocrText: await _ocrTextFor(view),
          )
        : const <String, int>{};
    if (hasFolder) {
      await routing.learnDocumentTerms(chosenFolderId, counts, sign: 1);
      if (rejected != null) {
        await routing.learnDocumentTerms(rejected, counts, sign: -1);
      }
      if (view.doc.folderId != chosenFolderId) {
        await archive.moveDocumentToFolder(
          documentId,
          chosenFolderId,
          auditEvent: 'manual_routed',
        );
      }
    }
    final actionDocType =
        actions['doc_type'] is String &&
            (actions['doc_type'] as String).trim().isNotEmpty
        ? (actions['doc_type'] as String).trim()
        : null;
    final actionCategory =
        actions['category'] is String &&
            (actions['category'] as String).trim().isNotEmpty
        ? (actions['category'] as String).trim()
        : null;
    final actionBuffer = actions['buffer_days'] is List
        ? jsonEncode(
            (actions['buffer_days'] as List)
                .map((e) => int.tryParse(e.toString()) ?? 0)
                .where((e) => e > 0)
                .toList(),
          )
        : null;
    final actionRetention = actions['retention_years'] is num
        ? dateToMs(
            DateTime(
              _now().year + (actions['retention_years'] as num).toInt(),
              _now().month,
              _now().day,
            ),
          )
        : null;
    _clearSuggestionFields(custom);
    await repo.patchDocument(
      documentId,
      DocumentsCompanion(
        routingConfirmed: const d.Value(1),
        routingConfidence: const d.Value(1.0),
        customFieldsJson: d.Value(jsonEncode(custom)),
        docType: actionDocType != null
            ? d.Value(actionDocType)
            : const d.Value.absent(),
        category: actionCategory != null
            ? d.Value(actionCategory)
            : const d.Value.absent(),
        bufferDaysJson: actionBuffer != null
            ? d.Value(actionBuffer)
            : const d.Value.absent(),
        retentionUntil: actionRetention != null
            ? d.Value(actionRetention)
            : const d.Value.absent(),
      ),
      auditEvent: 'routing_confirmed',
    );
    final actionTags = actions['tags'];
    if (actionTags is List && actionTags.isNotEmpty) {
      final names = <String>{
        ...view.tags.map((t) => t.name),
        ...actionTags
            .map((e) => e.toString().replaceAll('#', '').trim())
            .where((e) => e.isNotEmpty),
      };
      await repo.setDocumentTags(documentId, names.toList(), silent: true);
    }
  }

  /// Called after OCR/import: high confidence moves automatically (marked
  /// `routing_confirmed=0`), medium stores a suggestion without moving.
  Future<RoutingDecision?> autoRouteDocument(String documentId) async {
    final decision = await classifyDocument(documentId);
    if (decision == null) return null;
    if (decision.confidence >= highThreshold) {
      await applyBatchSort(
        [decision],
        confirmed: false,
        learn: false,
        auto: true,
      );
      return decision;
    }
    final ruleSuggestion =
        decision.source == 'rule' && decision.confidence < highThreshold;
    if (decision.confidence >= mediumThreshold || ruleSuggestion) {
      final repo = archive.repo;
      final view = await repo.loadView(documentId);
      if (view == null) return decision;
      final custom = Map<String, dynamic>.from(
        _decodeJsonMap(view.doc.customFieldsJson),
      );
      custom['routing_suggestion_path'] = decision.resolvedPath;
      custom['routing_suggestion_folder_id'] = decision.targetFolderId;
      custom['routing_suggestion_rule_id'] =
          decision.matchedRuleId ?? decision.source;
      custom['routing_suggestion_source'] = decision.source;
      if (decision.alternatives.isNotEmpty) {
        custom['routing_suggestion_alternatives'] = [
          for (final a in decision.alternatives) a.toJson(),
        ];
      } else {
        custom.remove('routing_suggestion_alternatives');
      }
      final actionOnly =
          decision.targetFolderId == null &&
          decision.resolvedPath.trim().isEmpty &&
          decision.autoActions.isNotEmpty;
      custom['routing_suggestion_action_only'] = actionOnly;
      if (decision.autoActions.isNotEmpty) {
        custom['routing_suggestion_actions_json'] = jsonEncode(
          decision.autoActions,
        );
      } else {
        custom.remove('routing_suggestion_actions_json');
      }
      await repo.patchDocument(
        documentId,
        DocumentsCompanion(
          autoRoutedRuleId: d.Value(decision.matchedRuleId ?? decision.source),
          routingConfidence: d.Value(decision.confidence),
          routingConfirmed: const d.Value(0),
          customFieldsJson: d.Value(jsonEncode(custom)),
        ),
        auditEvent: 'routing_suggested',
        auditPayload: {'path': decision.resolvedPath},
      );
    } else {
      // Low confidence: clear a stale suggestion so the previous bar does not
      // remain stuck on the card.
      final repo = archive.repo;
      final view = await repo.loadView(documentId);
      if (view != null) {
        final custom = Map<String, dynamic>.from(
          _decodeJsonMap(view.doc.customFieldsJson),
        );
        final hadSuggestion = custom.keys.any(
          (k) => k.startsWith('routing_suggestion_'),
        );
        _clearSuggestionFields(custom);
        if (hadSuggestion) {
          await repo.patchDocument(
            documentId,
            DocumentsCompanion(
              customFieldsJson: d.Value(jsonEncode(custom)),
              routingConfirmed: const d.Value(1),
            ),
            auditEvent: 'routing_suggestion_cleared',
          );
        }
      }
    }
    return decision;
  }

  Future<String?> applySingle(
    RoutingDecision decision, {
    bool confirmed = true,
    bool learn = true,
  }) => applyBatchSort([decision], confirmed: confirmed, learn: learn);

  /// Whether a rule's `actions_json` contains at least one supported action.
  static bool _hasAutoActions(Map<String, dynamic> actions) {
    if (actions.isEmpty) return false;
    if (actions['doc_type'] is String &&
        (actions['doc_type'] as String).trim().isNotEmpty) {
      return true;
    }
    if (actions['category'] is String &&
        (actions['category'] as String).trim().isNotEmpty) {
      return true;
    }
    if (actions['tags'] is List && (actions['tags'] as List).isNotEmpty) {
      return true;
    }
    if (actions['buffer_days'] is List &&
        (actions['buffer_days'] as List).isNotEmpty) {
      return true;
    }
    if (actions['retention_years'] is num) return true;
    if (actions['is_archived'] is bool) return true;
    return false;
  }

  Future<RuleDocumentInput> _inputFor(DocumentView view, String ocrText) async {
    final atts = view.attachments.where((a) => a.isDeleted == 0).toList();
    final primary = atts.isEmpty ? null : atts.first;
    int? ocrQuality;
    for (final att in atts) {
      final score = att.ocrQualityScore;
      if (score != null && (ocrQuality == null || score > ocrQuality)) {
        ocrQuality = score;
      }
    }
    String ocrStatus;
    if (atts.isEmpty) {
      ocrStatus = 'pending';
    } else if (atts.any((a) => a.ocrStatus == 'done')) {
      ocrStatus = 'done';
    } else {
      final first = atts.first.ocrStatus;
      ocrStatus = first.isEmpty ? 'pending' : first;
    }
    return RuleDocumentInput(
      documentId: view.id,
      title: view.doc.title,
      docNumber: view.doc.docNumber ?? '',
      issuer: view.doc.issuer ?? '',
      ownerName: view.doc.ownerName ?? '',
      category: view.doc.category ?? '',
      docType: view.doc.docType,
      physicalLocation: view.doc.physicalLocation ?? '',
      inventoryCode: view.doc.inventoryCode ?? '',
      originalFilename: primary?.originalFilename ?? '',
      tags: view.tags.map((t) => t.name).toList(),
      ocrText: ocrText,
      estimatedCost: view.doc.estimatedCost,
      currency: view.doc.currency,
      ocrQuality: ocrQuality,
      ocrStatus: ocrStatus,
      isArchived: view.isArchived,
      isInbox: view.isInbox,
      issueDate: msToDate(view.doc.issueDate),
      dueDate: msToDate(view.doc.dueDate),
      workspaceId: view.doc.workspaceId,
      now: _now(),
    );
  }

  Future<String> _ocrTextFor(DocumentView view) async {
    final parts = <String>[];
    for (final att in view.attachments) {
      if (att.isDeleted != 0) continue;
      final text = await archive.repo.readOcrText(att);
      if (text != null && text.trim().isNotEmpty) parts.add(text.trim());
    }
    return parts.join('\n');
  }

  Future<String?> _findFolderIdByPath(
    String workspaceId,
    List<String> segments,
  ) async {
    final folders = await archive.allFolders();
    final wanted = segments.join(' / ').toLowerCase();
    for (final f in folders) {
      if (f.workspaceId != workspaceId) continue;
      final path = _pathOf(folders, f.id)?.toLowerCase();
      if (path == wanted) return f.id;
    }
    return null;
  }

  String? _pathOf(List<dynamic> folders, String? id) {
    if (id == null) return null;
    final byId = <String, dynamic>{for (final f in folders) f.id.toString(): f};
    var current = byId[id];
    if (current == null) return null;
    final names = <String>[];
    final visited = <String>{};
    while (current != null) {
      final cid = current.id.toString();
      if (!visited.add(cid)) return null;
      names.insert(0, current.name.toString());
      final parent = current.parentId?.toString();
      current = parent == null ? null : byId[parent];
    }
    return names.join(' / ');
  }

  static Map<String, dynamic> _decodeJsonMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    return const {};
  }
}
