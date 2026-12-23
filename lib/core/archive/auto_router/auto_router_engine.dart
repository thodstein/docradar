import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../../utils/dr_date.dart';
import '../../database/app_database.dart';
import '../../../data/models.dart';
import '../../../features/archive/data/archive_repository.dart';
import '../../../features/archive/data/routing_repository.dart';
import '../../../features/archive/domain/routing_decision.dart';
import '../auto_router/local_classifier.dart';
import '../auto_router/rules_evaluator.dart';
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
    double highThreshold = highConfidenceThreshold,
    double mediumThreshold = mediumConfidenceThreshold,
    DateTime Function()? now,
    Uuid? uuid,
  }) : _rules = rulesEvaluator,
       _classifier = classifier,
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
  final DateTime Function() _now;
  final Uuid _uuid;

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
    if (view == null || view.doc.isDeleted == 1) return null;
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
        .where((f) => f.workspaceId == view.doc.workspaceId)
        .toList();
    if (workspaceFolders.isEmpty) return null;
    final folderIds = workspaceFolders.map((f) => f.id).toSet();
    final terms = await routing.terms(folderIds: folderIds);
    if (terms.isEmpty) return null;
    final counts = TextTokenizer.documentTermCounts(
      title: view.doc.title,
      issuer: view.doc.issuer ?? '',
      ownerName: view.doc.ownerName ?? '',
      ocrText: text,
    );
    if (counts.isEmpty) return null;
    final score = _classifier.best(
      docTermCounts: counts,
      terms: terms,
      folderIds: folderIds,
    );
    if (score == null) return null;
    final path = _pathOf(folders, score.folderId) ?? '';
    return RoutingDecision(
      documentId: documentId,
      targetFolderId: score.folderId,
      resolvedPath: path,
      confidence: score.confidence.clamp(0.0, 0.95),
      source: score.source,
      reason: score.reason,
    );
  }

  Future<List<RoutingDecision>> previewBatchSort(
    List<String> documentIds, {
    bool onlyInbox = false,
  }) async {
    final out = <RoutingDecision>[];
    for (final id in documentIds) {
      if (onlyInbox) {
        final v = await archive.repo.loadView(id);
        if (v == null || !v.isInbox) continue;
      }
      final d = await classifyDocument(id);
      if (d != null) out.add(d);
    }
    return out;
  }

  /// Applies approved decisions as one journaled batch. With `confirmed=false`
  /// this is a high-confidence automatic pass (`routing_confirmed = 0`).
  Future<String> applyBatchSort(
    List<RoutingDecision> approvedDecisions, {
    bool confirmed = true,
    bool learn = true,
    bool auto = false,
  }) async {
    final repo = archive.repo;
    final moves = <Map<String, dynamic>>[];
    for (final decision in approvedDecisions) {
      final view = await repo.loadView(decision.documentId);
      if (view == null || view.doc.isDeleted == 1) continue;
      var folderId = decision.targetFolderId;
      if (folderId != null) {
        final f = await archive.folderById(folderId);
        if (f == null || f.isDeleted == 1) folderId = null;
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
      if (folderId == null) continue;
      final actions = decision.autoActions;
      final oldFolderId = view.doc.folderId;
      final oldIsArchived = view.doc.isArchived;
      final oldArchivedAt = view.doc.archivedAt;
      final archivedAction = actions['is_archived'];
      final archived = archivedAction is bool ? archivedAction : null;
      await archive.moveDocumentToFolder(
        decision.documentId,
        folderId,
        archived: archived,
        auditEvent: auto ? 'auto_routed' : 'routed',
      );

      final patch = DocumentsCompanion(
        autoRoutedRuleId: d.Value(decision.matchedRuleId ?? decision.source),
        routingConfidence: d.Value(decision.confidence.clamp(0.0, 1.0)),
        routingConfirmed: d.Value(confirmed ? 1 : 0),
        docType: actions['doc_type'] is String
            ? d.Value(actions['doc_type'] as String)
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
      if (learn) {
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
        'to_folder_id': folderId,
        'old_resolved_path': decision.resolvedPath,
      });
    }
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
    for (final raw in moves) {
      final m = raw.cast<String, dynamic>();
      final docId = m['doc_id']?.toString();
      if (docId == null || docId.isEmpty) continue;
      final doc = await (repo.db.select(
        repo.db.documents,
      )..where((t) => t.id.equals(docId))).getSingleOrNull();
      if (doc == null) continue;
      await repo.patchDocument(
        docId,
        DocumentsCompanion(
          folderId: d.Value(m['old_folder_id']?.toString()),
          isArchived: d.Value((m['old_is_archived'] as num?)?.toInt() ?? 0),
          archivedAt: d.Value((m['old_archived_at'] as num?)?.toInt()),
          statusOverride: d.Value(m['old_status_override']?.toString()),
          routingConfirmed: const d.Value(1),
        ),
        auditEvent: 'routing_undone',
        auditPayload: {'batch_id': batchId},
      );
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

  /// Records a manual folder transfer / accepted suggestion and trains terms.
  Future<void> recordUserFeedback({
    required String documentId,
    required String chosenFolderId,
    String? rejectedFolderId,
  }) async {
    final repo = archive.repo;
    final view = await repo.loadView(documentId);
    if (view == null) return;
    final chosen = await archive.folderById(chosenFolderId);
    if (chosen == null || chosen.isDeleted == 1) {
      throw const ArchiveException('Выбранная папка не найдена.');
    }
    final counts = TextTokenizer.documentTermCounts(
      title: view.doc.title,
      issuer: view.doc.issuer ?? '',
      ownerName: view.doc.ownerName ?? '',
      ocrText: await _ocrTextFor(view),
    );
    await routing.learnDocumentTerms(chosenFolderId, counts, sign: 1);
    if (rejectedFolderId != null &&
        rejectedFolderId.isNotEmpty &&
        rejectedFolderId != chosenFolderId) {
      await routing.learnDocumentTerms(rejectedFolderId, counts, sign: -1);
    }
    if (view.doc.folderId != chosenFolderId) {
      await archive.moveDocumentToFolder(
        documentId,
        chosenFolderId,
        auditEvent: 'manual_routed',
      );
    }
    final custom = Map<String, dynamic>.from(
      _decodeJsonMap(view.doc.customFieldsJson),
    );
    custom.remove('routing_suggestion_path');
    custom.remove('routing_suggestion_folder_id');
    custom.remove('routing_suggestion_rule_id');
    await repo.patchDocument(
      documentId,
      DocumentsCompanion(
        routingConfirmed: const d.Value(1),
        routingConfidence: const d.Value(1.0),
        customFieldsJson: d.Value(jsonEncode(custom)),
      ),
      auditEvent: 'routing_confirmed',
    );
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
        final hadSuggestion = custom.remove('routing_suggestion_path') != null;
        custom.remove('routing_suggestion_folder_id');
        custom.remove('routing_suggestion_rule_id');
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

  Future<String> applySingle(
    RoutingDecision decision, {
    bool confirmed = true,
    bool learn = true,
  }) => applyBatchSort([decision], confirmed: confirmed, learn: learn);

  Future<RuleDocumentInput> _inputFor(DocumentView view, String ocrText) async {
    final atts = view.attachments.where((a) => a.isDeleted == 0).toList();
    final primary = atts.isEmpty ? null : atts.first;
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
      issueDate: msToDate(view.doc.issueDate),
      dueDate: msToDate(view.doc.dueDate),
      workspaceId: view.doc.workspaceId,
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
