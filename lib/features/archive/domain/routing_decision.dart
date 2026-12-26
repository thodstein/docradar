/// Alternative candidate folder returned by AutoRouterEngine.
class RoutingAlternative {
  const RoutingAlternative({
    required this.folderId,
    required this.resolvedPath,
    required this.confidence,
    required this.source,
  });

  final String folderId;
  final String resolvedPath;
  final double confidence;
  final String source;

  Map<String, dynamic> toJson() => {
    'folder_id': folderId,
    'resolved_path': resolvedPath,
    'confidence': confidence,
    'source': source,
  };

  factory RoutingAlternative.fromJson(Map<String, dynamic> json) =>
      RoutingAlternative(
        folderId: (json['folder_id'] ?? '').toString(),
        resolvedPath: (json['resolved_path'] ?? '').toString(),
        confidence: ((json['confidence'] as num?)?.toDouble() ?? 0).clamp(
          0.0,
          1.0,
        ),
        source: (json['source'] ?? 'taxonomy').toString(),
      );
}

/// Result of AutoRouterEngine classification for a single document.
class RoutingDecision {
  const RoutingDecision({
    required this.documentId,
    required this.targetFolderId,
    required this.resolvedPath,
    required this.confidence,
    required this.source,
    required this.reason,
    this.matchedRuleId,
    this.autoActions = const {},
    this.alternatives = const [],
  });

  final String documentId;
  final String? targetFolderId;
  final String resolvedPath;
  final double confidence;
  final String source; // rule | taxonomy | ml_tfidf | ai_local | ai_api
  final String reason;
  final String? matchedRuleId;
  final Map<String, dynamic> autoActions;
  final List<RoutingAlternative> alternatives;

  bool get isHighConfidence => confidence >= 0.8;
  bool get isMediumConfidence => confidence >= 0.5 && confidence < 0.8;

  Map<String, dynamic> toJson() => {
    'document_id': documentId,
    'target_folder_id': targetFolderId,
    'resolved_path': resolvedPath,
    'confidence': confidence,
    'source': source,
    'reason': reason,
    'matched_rule_id': matchedRuleId,
    'auto_actions': autoActions,
    if (alternatives.isNotEmpty)
      'alternatives': [for (final a in alternatives) a.toJson()],
  };

  factory RoutingDecision.fromJson(Map<String, dynamic> json) =>
      RoutingDecision(
        documentId: (json['document_id'] ?? '').toString(),
        targetFolderId: json['target_folder_id']?.toString(),
        resolvedPath: (json['resolved_path'] ?? '').toString(),
        confidence: ((json['confidence'] as num?)?.toDouble() ?? 0).clamp(
          0.0,
          1.0,
        ),
        source: (json['source'] ?? 'taxonomy').toString(),
        reason: (json['reason'] ?? '').toString(),
        matchedRuleId: json['matched_rule_id']?.toString(),
        autoActions:
            (json['auto_actions'] as Map?)?.cast<String, dynamic>() ?? const {},
        alternatives: [
          for (final raw in (json['alternatives'] as List? ?? const []))
            if (raw is Map)
              RoutingAlternative.fromJson(raw.cast<String, dynamic>()),
        ],
      );
}

/// Persisted Level 1 rule row projection.
class RoutingRuleSpec {
  const RoutingRuleSpec({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.priority,
    required this.isEnabled,
    required this.conditions,
    this.targetFolderId,
    this.targetPathTemplate,
    this.actions = const {},
    this.minConfidence = 0.8,
  });

  final String id;
  final String workspaceId;
  final String name;
  final int priority;
  final bool isEnabled;
  final Map<String, dynamic> conditions;
  final String? targetFolderId;
  final String? targetPathTemplate;
  final Map<String, dynamic> actions;
  final double minConfidence;

  factory RoutingRuleSpec.fromJson(Map<String, dynamic> json) =>
      RoutingRuleSpec(
        id: (json['id'] ?? '').toString(),
        workspaceId: (json['workspace_id'] ?? '').toString(),
        name: (json['name'] ?? 'Правило').toString(),
        priority: (json['priority'] as num?)?.toInt() ?? 100,
        isEnabled: json['is_enabled'] != 0 && json['is_enabled'] != false,
        conditions:
            (json['conditions'] as Map?)?.cast<String, dynamic>() ??
            _decodeMap(json['conditions_json']),
        targetFolderId: json['target_folder_id']?.toString(),
        targetPathTemplate: json['target_path_template']?.toString(),
        actions:
            (json['actions'] as Map?)?.cast<String, dynamic>() ??
            _decodeMap(json['actions_json']),
        minConfidence: ((json['min_confidence'] as num?)?.toDouble() ?? 0.8)
            .clamp(0.0, 1.0),
      );

  static Map<String, dynamic> _decodeMap(Object? raw) {
    if (raw is Map) return raw.cast<String, dynamic>();
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        // Local import-free JSON decode via dart:convert would create a cycle;
        // keep raw strings rare by always decoding in repositories.
      } catch (_) {}
    }
    return const {};
  }
}
