import 'dart:convert';

import '../../../features/archive/domain/routing_decision.dart';

/// Input fields evaluated by hard routing rules.
class RuleDocumentInput {
  const RuleDocumentInput({
    required this.documentId,
    required this.title,
    this.docNumber = '',
    this.issuer = '',
    this.ownerName = '',
    this.category = '',
    this.docType = 'standard',
    this.physicalLocation = '',
    this.inventoryCode = '',
    this.originalFilename = '',
    this.tags = const [],
    this.ocrText = '',
    this.issueDate,
    this.dueDate,
    this.workspaceId = '',
  });

  final String documentId;
  final String title;
  final String docNumber;
  final String issuer;
  final String ownerName;
  final String category;
  final String docType;
  final String physicalLocation;
  final String inventoryCode;
  final String originalFilename;
  final List<String> tags;
  final String ocrText;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final String workspaceId;

  String? field(String name) => switch (name) {
    'title' => title,
    'doc_number' || 'number' => docNumber,
    'issuer' || 'sender' || 'authority' => issuer,
    'owner_name' || 'owner' => ownerName,
    'category' => category,
    'doc_type' => docType,
    'physical_location' || 'location' => physicalLocation,
    'inventory_code' || 'barcode' => inventoryCode,
    'original_filename' || 'filename' => originalFilename,
    'ocr_text' || 'ocr' || 'text' => ocrText,
    'tags' || 'tag' => tags.join(' '),
    _ => null,
  };
}

/// Result of the hard rules pass.
class RuleEvaluation {
  const RuleEvaluation({
    required this.rule,
    this.targetFolderId,
    this.targetPathTemplate,
    required this.reason,
    required this.autoActions,
  });

  final RoutingRuleSpec rule;
  final String? targetFolderId;
  final String? targetPathTemplate;
  final String reason;
  final Map<String, dynamic> autoActions;
}

/// Pure-Dart Level 1 conditions/template evaluator.
class RulesEvaluator {
  const RulesEvaluator();

  RuleEvaluation? evaluate(
    List<RoutingRuleSpec> rules,
    RuleDocumentInput input,
  ) {
    final ordered = [...rules.where((r) => r.isEnabled)]
      ..sort((a, b) => a.priority.compareTo(b.priority));
    for (final rule in ordered) {
      if (rule.workspaceId.isNotEmpty &&
          input.workspaceId.isNotEmpty &&
          rule.workspaceId != input.workspaceId) {
        continue;
      }
      final match = _matchGroup(rule.conditions, input);
      if (!match.matched) continue;
      final reason =
          'Правило «${rule.name}» (найдено: ${match.evidence.isEmpty ? 'условия совпали' : match.evidence.take(3).join(', ')})';
      return RuleEvaluation(
        rule: rule,
        targetFolderId: rule.targetFolderId,
        targetPathTemplate: rule.targetPathTemplate,
        reason: reason,
        autoActions: rule.actions,
      );
    }
    return null;
  }

  static Map<String, dynamic> decodeJsonMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    return const {};
  }

  _MatchResult _matchGroup(Map<String, dynamic> group, RuleDocumentInput in0) {
    final list = group['rules'];
    if (list is! List || list.isEmpty) {
      // Shorthand single condition map.
      if (group.containsKey('field')) return _matchCondition(group, in0);
      return const _MatchResult(false, []);
    }
    final op = (group['op'] ?? 'AND').toString().toUpperCase();
    final isOr = op == 'OR';
    final evidence = <String>[];
    var matchedCount = 0;
    for (final raw in list) {
      if (raw is! Map) continue;
      final cond = raw.cast<String, dynamic>();
      final result =
          cond.containsKey('rules') ||
              cond['op'] is String && cond['field'] == null
          ? _matchGroup(cond, in0)
          : _matchCondition(cond, in0);
      if (result.matched) {
        matchedCount++;
        evidence.addAll(result.evidence);
        if (isOr) return _MatchResult(true, evidence);
      } else if (!isOr) {
        return const _MatchResult(false, []);
      }
    }
    final matched = isOr ? matchedCount > 0 : matchedCount == list.length;
    return _MatchResult(matched, evidence);
  }

  _MatchResult _matchCondition(
    Map<String, dynamic> cond,
    RuleDocumentInput input,
  ) {
    final field = (cond['field'] ?? '').toString();
    if (field.isEmpty) return const _MatchResult(false, []);
    if (field == 'tag' || field == 'tag_equals') {
      final rawVal = cond['value'] ?? cond['equals'] ?? '';
      final wanted = rawVal.toString().replaceAll('#', '').toLowerCase();
      final matched = input.tags.any(
        (t) => t.replaceAll('#', '').toLowerCase() == wanted,
      );
      return _MatchResult(matched, matched ? ['#$wanted'] : []);
    }
    final actual = (input.field(field) ?? '');
    final operator = (cond['operator'] ?? cond['match'] ?? _inferOperator(cond))
        .toString()
        .toLowerCase();
    final rawExpected =
        cond['value'] ?? cond['pattern'] ?? cond['contains'] ?? '';
    final expected = rawExpected is List
        ? rawExpected.map((e) => e.toString()).toList()
        : [rawExpected.toString()];
    final hay = actual.toLowerCase().replaceAll('ё', 'е');
    bool ok = false;
    String evidence = expected.first;
    switch (operator) {
      case 'equals':
      case 'eq':
      case '==':
        ok =
            hay.trim() ==
            expected.first.toLowerCase().replaceAll('ё', 'е').trim();
      case 'contains':
      case 'includes':
      case 'icontains':
        ok = expected.any(
          (e) =>
              e.isNotEmpty &&
              hay.contains(e.toLowerCase().replaceAll('ё', 'е')),
        );
        if (ok) {
          evidence = expected.firstWhere(
            (e) =>
                e.isNotEmpty &&
                hay.contains(e.toLowerCase().replaceAll('ё', 'е')),
            orElse: () => expected.first,
          );
        }
      case 'not_contains':
      case 'excludes':
        ok = expected.every(
          (e) => !hay.contains(e.toLowerCase().replaceAll('ё', 'е')),
        );
      case 'starts_with':
      case 'prefix':
        ok = expected.any(
          (e) => hay.startsWith(e.toLowerCase().replaceAll('ё', 'е')),
        );
      case 'ends_with':
      case 'suffix':
        ok = expected.any(
          (e) => hay.endsWith(e.toLowerCase().replaceAll('ё', 'е')),
        );
      case 'regex':
      case 'matches':
        try {
          ok = RegExp(
            rawExpected.toString(),
            caseSensitive: false,
          ).hasMatch(actual);
        } catch (_) {
          ok = false;
        }
      case 'in':
        ok = expected.any((e) => e.toLowerCase() == hay.trim());
      case 'exists':
      case 'not_empty':
        ok = actual.trim().isNotEmpty;
      case 'empty':
        ok = actual.trim().isEmpty;
      default:
        ok = expected.any(
          (e) =>
              e.isNotEmpty &&
              hay.contains(e.toLowerCase().replaceAll('ё', 'е')),
        );
    }
    return _MatchResult(ok, ok && evidence.isNotEmpty ? [evidence] : []);
  }

  String _inferOperator(Map<String, dynamic> cond) {
    for (final key in const [
      'contains',
      'equals',
      'starts_with',
      'ends_with',
      'regex',
      'matches',
      'not_contains',
      'in',
    ]) {
      if (cond.containsKey(key)) return key;
    }
    return 'contains';
  }

  /// Expands `{year}`, `{month}`, `{issuer}`, `{owner}` into safe segments.
  static List<String> templateSegments(
    String template,
    RuleDocumentInput input, {
    DateTime? now,
  }) {
    final date = input.issueDate ?? input.dueDate ?? now ?? DateTime.now();
    final replacements = {
      '{year}': date.year.toString(),
      '{month}': date.month.toString().padLeft(2, '0'),
      '{issuer}': sanitizeSegment(
        input.issuer.trim().isEmpty ? 'Не указан' : input.issuer.trim(),
      ),
      '{owner}': sanitizeSegment(
        input.ownerName.trim().isEmpty ? 'Не указан' : input.ownerName.trim(),
      ),
    };
    var rendered = template.trim();
    replacements.forEach((k, v) => rendered = rendered.replaceAll(k, v));
    final rawSegments = rendered
        .split(RegExp(r'[/\\]+'))
        .map((e) => sanitizeSegment(e))
        .where((e) => e.isNotEmpty)
        .toList();
    return rawSegments.isEmpty ? const ['Без названия'] : rawSegments;
  }

  static String sanitizeSegment(String raw) {
    var s = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '')
        .trim();
    if (s.length > 80) s = s.substring(0, 80).trim();
    return s;
  }
}

class _MatchResult {
  const _MatchResult(this.matched, this.evidence);
  final bool matched;
  final List<String> evidence;
}
