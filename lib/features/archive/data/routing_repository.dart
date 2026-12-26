import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:flutter/services.dart' show rootBundle;
import 'package:uuid/uuid.dart';

import '../../../core/archive/auto_router/local_classifier.dart';
import '../../../core/archive/auto_router/rules_evaluator.dart';
import '../../../core/archive/auto_router/text_tokenizer.dart';
import '../../../core/database/app_database.dart';
import '../../../data/document_repository.dart';
import '../domain/folder_set.dart';
import '../domain/routing_decision.dart';
import 'archive_repository.dart';

class PresetImportResult {
  const PresetImportResult({
    required this.foldersCreated,
    required this.rulesImported,
    required this.termsImported,
  });

  final int foldersCreated;
  final int rulesImported;
  final int termsImported;

  String get summary =>
      'Пресеты подключены: папок $foldersCreated, правил $rulesImported, терминов $termsImported.';
}

/// Offline routing rules, category presets and on-device classifier learning.
class RoutingRepository {
  RoutingRepository({required this.repo, required this.archive, Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  final VaultRepository repo;
  final ArchiveRepository archive;
  final Uuid _uuid;
  AppDatabase get db => repo.db;
  String get deviceId => repo.deviceId;
  String _hlc() => repo.clock.tick();
  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  Future<List<RoutingRuleSpec>> rules({
    String? workspaceId,
    bool includeDisabled = true,
  }) async {
    final rows = await (db.select(
      db.routingRules,
    )..orderBy([(t) => d.OrderingTerm.asc(t.priority)])).get();
    final out = <RoutingRuleSpec>[];
    for (final r in rows) {
      if (r.isDeleted == 1) continue;
      if (!includeDisabled && r.isEnabled == 0) continue;
      if (workspaceId != null &&
          workspaceId.isNotEmpty &&
          r.workspaceId != workspaceId) {
        continue;
      }
      out.add(
        RoutingRuleSpec(
          id: r.id,
          workspaceId: r.workspaceId,
          name: r.name,
          priority: r.priority,
          isEnabled: r.isEnabled == 1,
          conditions: RulesEvaluator.decodeJsonMap(r.conditionsJson),
          targetFolderId: r.targetFolderId,
          targetPathTemplate: r.targetPathTemplate,
          actions: RulesEvaluator.decodeJsonMap(r.actionsJson),
          minConfidence: r.minConfidence.clamp(0.0, 1.0),
        ),
      );
    }
    return out;
  }

  Future<RoutingRule> saveRule({
    String? id,
    String? workspaceId,
    required String name,
    int priority = 100,
    bool isEnabled = true,
    required Map<String, dynamic> conditions,
    String? targetFolderId,
    String? targetPathTemplate,
    Map<String, dynamic> actions = const {},
    double minConfidence = 0.8,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const ArchiveException('Название правила пустое.');
    final ws = workspaceId ?? await archive.defaultWorkspaceId();
    final rid = id ?? _uuid.v4();
    final condJson = jsonEncode(conditions);
    final actionsJson = actions.isEmpty ? null : jsonEncode(actions);
    if (targetFolderId != null && targetFolderId.isNotEmpty) {
      final f = await archive.folderById(targetFolderId);
      if (f == null || f.isDeleted == 1) {
        throw const ArchiveException('Целевая папка правила не найдена.');
      }
      if (f.workspaceId != ws) {
        throw const ArchiveException(
          'Целевая папка правила должна быть в том же пространстве.',
        );
      }
    }
    final existing = await (db.select(
      db.routingRules,
    )..where((t) => t.id.equals(rid))).getSingleOrNull();
    if (existing == null) {
      await db
          .into(db.routingRules)
          .insert(
            RoutingRulesCompanion.insert(
              id: rid,
              workspaceId: ws,
              name: clean,
              priority: d.Value(priority),
              isEnabled: d.Value(isEnabled ? 1 : 0),
              conditionsJson: condJson,
              targetFolderId: d.Value(_empty(targetFolderId)),
              targetPathTemplate: d.Value(_empty(targetPathTemplate)),
              actionsJson: d.Value(actionsJson),
              minConfidence: d.Value(minConfidence.clamp(0.0, 1.0)),
              hlcUpdatedAt: _hlc(),
              originDeviceId: deviceId,
            ),
          );
    } else {
      await (db.update(db.routingRules)..where((t) => t.id.equals(rid))).write(
        RoutingRulesCompanion(
          name: d.Value(clean),
          priority: d.Value(priority),
          isEnabled: d.Value(isEnabled ? 1 : 0),
          conditionsJson: d.Value(condJson),
          targetFolderId: d.Value(_empty(targetFolderId)),
          targetPathTemplate: d.Value(_empty(targetPathTemplate)),
          actionsJson: d.Value(actionsJson),
          minConfidence: d.Value(minConfidence.clamp(0.0, 1.0)),
          hlcUpdatedAt: d.Value(_hlc()),
          originDeviceId: d.Value(deviceId),
        ),
      );
    }
    await _logRule(rid);
    return (await (db.select(
      db.routingRules,
    )..where((t) => t.id.equals(rid))).getSingle());
  }

  /// Most recent non-reverted batch (so Batch Undo survives app restarts).
  Future<String?> latestBatchId() async {
    final rows =
        await (db.select(db.routingBatches)
              ..where((t) => t.isDeleted.equals(0) & t.isReverted.equals(0))
              ..orderBy([(t) => d.OrderingTerm.desc(t.createdAt)])
              ..limit(1))
            .get();
    return rows.isEmpty ? null : rows.first.id;
  }

  Future<void> setRuleEnabled(String id, bool enabled) async {
    await (db.update(db.routingRules)..where((t) => t.id.equals(id))).write(
      RoutingRulesCompanion(
        isEnabled: d.Value(enabled ? 1 : 0),
        hlcUpdatedAt: d.Value(_hlc()),
        originDeviceId: d.Value(deviceId),
      ),
    );
    await _logRule(id);
  }

  Future<void> deleteRule(String id) async {
    await (db.update(db.routingRules)..where((t) => t.id.equals(id))).write(
      RoutingRulesCompanion(
        isDeleted: const d.Value(1),
        hlcUpdatedAt: d.Value(_hlc()),
        originDeviceId: d.Value(deviceId),
      ),
    );
    await repo.logSyncChange(
      'routing_rule',
      id,
      table: 'routing_rules',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
  }

  Future<void> _logRule(String id) => repo.logSyncChange(
    'routing_rule',
    id,
    table: 'routing_rules',
    pk: ['id'],
    pkValues: [id],
  );

  Future<List<ClassifierTerm>> terms({
    String? workspaceId,
    Iterable<String>? folderIds,
  }) async {
    final rows = await (db.select(db.folderClassifierTerms).get());
    final allowed = folderIds?.toSet();
    Set<String>? wsFolders;
    if (workspaceId != null && workspaceId.isNotEmpty) {
      wsFolders = (await archive.allFolders())
          .where((f) => f.workspaceId == workspaceId)
          .map((f) => f.id)
          .toSet();
    }
    return rows
        .where(
          (r) =>
              r.isDeleted == 0 &&
              (allowed == null || allowed.contains(r.folderId)) &&
              (wsFolders == null || wsFolders.contains(r.folderId)),
        )
        .map(
          (r) => ClassifierTerm(
            folderId: r.folderId,
            term: r.term,
            manualWeight: r.manualWeight,
            learnedCount: r.learnedCount,
          ),
        )
        .toList();
  }

  Future<void> setFolderTerms(
    String folderId,
    Map<String, double> weights,
  ) async {
    final folder = await archive.folderById(folderId);
    if (folder == null || folder.isDeleted == 1) {
      throw const ArchiveException('Папка для терминов не найдена.');
    }
    final normalized = <String, double>{};
    weights.forEach((raw, value) {
      final term = TextTokenizer.tokenize(raw).join(' ');
      if (term.isEmpty) return;
      normalized[term] = value.clamp(-5.0, 5.0);
    });
    final existingRows = await (db.select(
      db.folderClassifierTerms,
    )..where((t) => t.folderId.equals(folderId))).get();
    final existing = {for (final r in existingRows) r.term: r};
    for (final entry in normalized.entries) {
      await _upsertTerm(
        folderId,
        entry.key,
        manualWeight: entry.value,
        learnedCount: existing[entry.key]?.learnedCount ?? 0,
        isDeleted: false,
      );
    }
    // Terms removed from the manual dictionary should not keep presets alive.
    for (final row in existingRows) {
      if (normalized.containsKey(row.term)) continue;
      if (row.learnedCount > 0 && row.manualWeight == 0) continue;
      await _upsertTerm(
        folderId,
        row.term,
        manualWeight: 0,
        learnedCount: row.learnedCount,
        isDeleted: row.learnedCount == 0,
      );
    }
  }

  /// Incrementally trains ([sign] = 1) or corrects ([sign] = -1) folder terms.
  Future<void> learnDocumentTerms(
    String folderId,
    Map<String, int> termCounts, {
    int sign = 1,
  }) async {
    final folder = await archive.folderById(folderId);
    if (folder == null || folder.isDeleted == 1) return;
    for (final entry in termCounts.entries) {
      if (entry.value <= 0) continue;
      final term = entry.key;
      final existing =
          await (db.select(db.folderClassifierTerms)..where(
                (t) => t.folderId.equals(folderId) & t.term.equals(term),
              ))
              .getSingleOrNull();
      final delta = sign * entry.value.clamp(1, 5);
      final next = ((existing?.learnedCount ?? 0) + delta).clamp(0, 1000000);
      if (existing == null && sign < 0) continue;
      await _upsertTerm(
        folderId,
        term,
        manualWeight: existing?.manualWeight ?? 0,
        learnedCount: next,
        isDeleted: false,
      );
    }
  }

  Future<void> _upsertTerm(
    String folderId,
    String term, {
    required double manualWeight,
    required int learnedCount,
    required bool isDeleted,
  }) async {
    final hlc = _hlc();
    final now = _nowMs();
    await db
        .into(db.folderClassifierTerms)
        .insertOnConflictUpdate(
          FolderClassifierTermsCompanion(
            folderId: d.Value(folderId),
            term: d.Value(term),
            manualWeight: d.Value(manualWeight),
            learnedCount: d.Value(learnedCount),
            updatedAt: d.Value(now),
            isDeleted: d.Value(isDeleted ? 1 : 0),
            hlcUpdatedAt: d.Value(hlc),
            originDeviceId: d.Value(deviceId),
          ),
        );
    await repo.logSyncChange(
      'classifier_term',
      '$folderId|$term',
      table: 'folder_classifier_terms',
      pk: ['folder_id', 'term'],
      pkValues: [folderId, term],
      operation: isDeleted ? 'delete' : 'upsert',
    );
  }

  /// Loads bundled `assets/presets/routing_presets.json` and imports selected
  /// (or all) category presets: folder tree, keyword weights and hard rules.
  Future<PresetImportResult> importPresets({
    List<String>? presetIds,
    String? workspaceId,
    DateTime? now,
  }) async {
    final raw = await rootBundle.loadString(
      'assets/presets/routing_presets.json',
    );
    final root = jsonDecode(raw) as Map<String, dynamic>;
    final presets = (root['presets'] as List)
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .where(
          (p) =>
              presetIds == null ||
              presetIds.isEmpty ||
              presetIds.contains(p['id']),
        )
        .toList();
    final ws = workspaceId ?? await archive.defaultWorkspaceId();
    final current = now ?? DateTime.now();
    var folders = 0;
    var rulesAdded = 0;
    var termsAdded = 0;
    for (final preset in presets) {
      final presetId = (preset['id'] ?? 'preset').toString();
      final beforeFolders = (await archive.allFolders()).length;
      for (final rawFolder in (preset['folders'] as List? ?? const [])) {
        if (rawFolder is! Map) continue;
        final f = rawFolder.cast<String, dynamic>();
        final templatePath = (f['path'] ?? '').toString();
        if (templatePath.trim().isEmpty) continue;
        final segments = _templatePreviewSegments(templatePath, current);
        if (segments.isEmpty) continue;
        final folderId = await archive.ensureFolderPath(
          segments,
          workspaceId: ws,
          icon: f['icon']?.toString(),
          colorHex: f['color_hex']?.toString(),
        );
        final weights = <String, double>{};
        (f['terms'] as Map? ?? const {}).forEach((rawTerm, rawWeight) {
          final w = (rawWeight as num?)?.toDouble() ?? 0;
          if (w != 0 && rawTerm.toString().trim().isNotEmpty) {
            weights[rawTerm.toString()] = w;
          }
        });
        if (weights.isNotEmpty) {
          final before = (await terms(folderIds: [folderId])).length;
          await setFolderTerms(folderId, weights);
          final after = (await terms(folderIds: [folderId])).length;
          termsAdded += (after - before).clamp(0, weights.length);
        }
      }
      folders += ((await archive.allFolders()).length - beforeFolders).clamp(
        0,
        9999,
      );
      final presetRules = preset['rules'];
      if (presetRules is List) {
        var idx = 0;
        for (final rawRule in presetRules) {
          if (rawRule is! Map) continue;
          idx++;
          final r = rawRule.cast<String, dynamic>();
          final ruleId = 'rule_preset_${presetId}_$idx';
          final existing = await (db.select(
            db.routingRules,
          )..where((t) => t.id.equals(ruleId))).getSingleOrNull();
          await saveRule(
            id: ruleId,
            workspaceId: ws,
            name: (r['name'] ?? 'Правило $presetId $idx').toString(),
            priority: (r['priority'] as num?)?.toInt() ?? 50,
            isEnabled: true,
            conditions:
                (r['conditions'] as Map?)?.cast<String, dynamic>() ?? const {},
            targetFolderId: r['target_folder_id']?.toString(),
            targetPathTemplate: r['target_path_template']?.toString(),
            actions:
                (r['actions'] as Map?)?.cast<String, dynamic>() ?? const {},
            minConfidence: (r['min_confidence'] as num?)?.toDouble() ?? 0.8,
          );
          if (existing == null) rulesAdded++;
        }
      }
    }
    return PresetImportResult(
      foldersCreated: folders,
      rulesImported: rulesAdded,
      termsImported: termsAdded,
    );
  }

  List<String> _templatePreviewSegments(String template, DateTime now) {
    final out = <String>[];
    for (final raw in template.split(RegExp(r'[/\\]+'))) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      // Dynamic per-document segments ({issuer}/{owner}/unknown placeholders)
      // must not become literal fake folders at preset import time. Rules
      // create the concrete dynamic subfolder when routing a document.
      if (RegExp(r'\{[^}]+\}').hasMatch(trimmed) &&
          !trimmed.contains('{year}') &&
          !trimmed.contains('{month}')) {
        break;
      }
      final segment = trimmed
          .replaceAll('{year}', now.year.toString())
          .replaceAll('{month}', now.month.toString().padLeft(2, '0'));
      if (RegExp(r'\{[^}]+\}').hasMatch(segment)) break;
      out.add(segment);
    }
    return out;
  }

  Future<List<String>> availablePresetNames() async {
    final raw = await rootBundle.loadString(
      'assets/presets/routing_presets.json',
    );
    final root = jsonDecode(raw) as Map<String, dynamic>;
    return (root['presets'] as List)
        .whereType<Map>()
        .map((p) => '${p['id']}|${p['name']}')
        .toList();
  }

  static const folderSetPresetType = 'folder_set';

  Future<List<FolderSet>> folderSets() async {
    final rows = await repo.savedPresets(folderSetPresetType);
    final out = <FolderSet>[];
    for (final row in rows) {
      try {
        final decoded = jsonDecode(row.configJson);
        if (decoded is Map) {
          out.add(
            FolderSet.fromPreset(
              id: row.id,
              name: row.name,
              config: decoded.cast<String, dynamic>(),
              updatedAt: row.updatedAt,
            ),
          );
        }
      } catch (_) {}
    }
    return out;
  }

  Future<FolderSet> saveFolderSet({
    String? id,
    required String name,
    String description = '',
    required List<FolderSetEntry> entries,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const ArchiveException('Укажите название сета папок.');
    }
    final cleanEntries = entries
        .where((e) => e.segments.isNotEmpty)
        .map(
          (e) => FolderSetEntry(
            path: e.normalizedPath,
            description: e.description.trim(),
            keywords: e.keywords,
            icon: e.icon,
            colorHex: e.colorHex,
            actions: e.actions,
          ),
        )
        .toList();
    if (cleanEntries.isEmpty) {
      throw const ArchiveException('Добавьте хотя бы одну папку в сет.');
    }
    final payload = {
      'description': description.trim(),
      'entries': [for (final e in cleanEntries) e.toJson()],
    };
    if (id != null && id.isNotEmpty) {
      await repo.updatePreset(id, cleanName, payload);
      return FolderSet(
        id: id,
        name: cleanName,
        description: description.trim(),
        entries: cleanEntries,
        updatedAt: _nowMs(),
      );
    }
    final saved = await repo.savePreset(folderSetPresetType, cleanName, payload);
    return FolderSet(
      id: saved.id,
      name: saved.name,
      description: description.trim(),
      entries: cleanEntries,
      updatedAt: saved.updatedAt,
    );
  }

  Future<void> deleteFolderSet(String id) => repo.deletePreset(id);

  /// Snapshots the existing Archive folder tree as a reusable [FolderSet].
  Future<FolderSet> createFolderSetFromArchive({
    required String name,
    String? workspaceId,
  }) async {
    final tree = await archive.tree();
    final all = (await archive.allFolders()).where((f) {
      if (f.isDeleted != 0) return false;
      if (workspaceId != null &&
          workspaceId.isNotEmpty &&
          f.workspaceId != workspaceId) {
        return false;
      }
      return true;
    }).toList();
    if (all.isEmpty) {
      throw const ArchiveException('В архиве ещё нет папок для сохранения в сет.');
    }
    final byPath = <String, FolderSetEntry>{};
    for (final f in all) {
      final path = tree.pathOf(f.id);
      if (path == null || path.isEmpty) continue;
      final key = path.toLowerCase();
      byPath.putIfAbsent(
        key,
        () => FolderSetEntry(
          path: path,
          description: (f.description ?? '').trim(),
          icon: f.icon,
          colorHex: f.colorHex,
        ),
      );
    }
    final entries = byPath.values.toList()
      ..sort((a, b) => a.normalizedPath.compareTo(b.normalizedPath));
    return saveFolderSet(
      name: name,
      description: 'Снимок текущих папок архива',
      entries: entries,
    );
  }

  /// Recomputes `learned_count` across the entire archive while preserving
  /// operator-defined `manual_weight` taxonomy entries.
  Future<({int documents, int folders, int terms})>
  rebuildClassifierFromArchive({
    String? workspaceId,
    bool Function(String workspaceId)? isWorkspaceAccessible,
  }) async {
    final allFolders = await archive.allFolders();
    final allowedFolderIds = <String>{
      for (final f in allFolders)
        if (f.isDeleted == 0 &&
            (workspaceId == null ||
                workspaceId.isEmpty ||
                f.workspaceId == workspaceId) &&
            (isWorkspaceAccessible == null ||
                isWorkspaceAccessible(f.workspaceId)))
          f.id,
    };
    if (allowedFolderIds.isEmpty) {
      return (documents: 0, folders: 0, terms: 0);
    }
    // Reset learned_count on target folders, keeping manual_weight untouched.
    final now = _nowMs();
    for (final fid in allowedFolderIds) {
      await (db.update(
        db.folderClassifierTerms,
      )..where((t) => t.folderId.equals(fid))).write(
        FolderClassifierTermsCompanion(
          learnedCount: const d.Value(0),
          updatedAt: d.Value(now),
        ),
      );
    }
    final allViews = await repo.loadAllViews(includeDeleted: false);
    var docsCount = 0;
    var termsCount = 0;
    final touchedFolders = <String>{};
    for (final v in allViews) {
      if (v.doc.isDeleted == 1 || v.doc.isLocked == 1) continue;
      final fid = v.doc.folderId;
      if (fid == null || !allowedFolderIds.contains(fid)) continue;
      final ocrParts = <String>[];
      for (final a in v.attachments) {
        if (a.isDeleted == 1) continue;
        final text = await repo.readOcrText(a);
        if (text != null && text.trim().isNotEmpty) ocrParts.add(text);
      }
      final counts = TextTokenizer.documentTermCounts(
        title: v.doc.title,
        issuer: v.doc.issuer ?? '',
        ownerName: v.doc.ownerName ?? '',
        ocrText: ocrParts.join('\n'),
      );
      if (counts.isEmpty) continue;
      await learnDocumentTerms(fid, counts, sign: 1);
      docsCount++;
      termsCount += counts.length;
      touchedFolders.add(fid);
    }
    return (
      documents: docsCount,
      folders: touchedFolders.length,
      terms: termsCount,
    );
  }

  static String? _empty(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}
