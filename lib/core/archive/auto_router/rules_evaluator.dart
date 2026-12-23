import 'dart:convert';

import '../../../features/archive/domain/routing_decision.dart';
import '../../utils/dr_date.dart';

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
    this.estimatedCost,
    this.currency = 'RUB',
    this.ocrQuality,
    this.ocrStatus = 'pending',
    this.isArchived = false,
    this.isInbox = false,
    this.issueDate,
    this.dueDate,
    this.workspaceId = '',
    this.now,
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
  final double? estimatedCost;
  final String currency;
  final int? ocrQuality;
  final String ocrStatus;
  final bool isArchived;
  final bool isInbox;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final String workspaceId;

  /// Fixed "today" for testable relative date conditions (`within_days`,
  /// `overdue`). Falls back to `DateTime.now()` when null.
  final DateTime? now;

  String? field(String name) {
    final key = name.trim().toLowerCase();
    switch (key) {
      case 'title':
        return title;
      case 'doc_number':
      case 'number':
        return docNumber;
      case 'issuer':
      case 'sender':
      case 'authority':
        return issuer;
      case 'owner_name':
      case 'owner':
        return ownerName;
      case 'category':
        return category;
      case 'doc_type':
        return docType;
      case 'physical_location':
      case 'location':
        return physicalLocation;
      case 'inventory_code':
      case 'barcode':
        return inventoryCode;
      case 'original_filename':
      case 'filename':
        return originalFilename;
      case 'ocr_text':
      case 'ocr':
      case 'text':
        return ocrText;
      case 'tags':
      case 'tag':
        return tags.join(' ');
      case 'estimated_cost':
      case 'amount':
      case 'cost':
        return estimatedCost == null ? '' : _formatNumber(estimatedCost!);
      case 'currency':
        return currency;
      case 'ocr_quality':
      case 'quality':
        return ocrQuality == null ? '' : ocrQuality.toString();
      case 'ocr_status':
        return ocrStatus;
      case 'is_archived':
        return isArchived ? '1' : '0';
      case 'is_inbox':
        return isInbox ? '1' : '0';
      case 'issue_date':
      case 'issued_date':
      case 'document_date':
      case 'date':
        return issueDate == null ? '' : formatIsoDate(issueDate!);
      case 'due_date':
      case 'deadline':
      case 'due':
        return dueDate == null ? '' : formatIsoDate(dueDate!);
    }
    return null;
  }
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

  static const _numericOperators = {
    'gt',
    'greater',
    '>',
    'gte',
    'greater_or_equal',
    '>=',
    'lt',
    'less',
    '<',
    'lte',
    'less_or_equal',
    '<=',
  };

  static const _dateOperators = {
    'before',
    'until',
    'after',
    'since',
    'on',
    'date_equals',
    'within_days',
    'overdue',
  };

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
    final operator = (cond['operator'] ?? cond['match'] ?? _inferOperator(cond))
        .toString()
        .toLowerCase();
    final rawExpected = _rawExpected(cond);
    if ((field == 'tag' || field == 'tag_equals') &&
        operator != 'has_tag' &&
        operator != 'not_has_tag') {
      final wanted = rawExpected
          .toString()
          .replaceAll('#', '')
          .trim()
          .toLowerCase();
      final matched = input.tags.any(
        (t) => t.replaceAll('#', '').trim().toLowerCase() == wanted,
      );
      return _MatchResult(matched, matched ? ['#$wanted'] : []);
    }
    if (operator == 'has_tag' || operator == 'not_has_tag') {
      final wantedTags = _asValueList(rawExpected)
          .map((e) => _normalize(e).replaceAll('#', ''))
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      if (wantedTags.isEmpty) return const _MatchResult(false, []);
      final tags = input.tags
          .map((t) => _normalize(t).replaceAll('#', ''))
          .where((t) => t.isNotEmpty)
          .toSet();
      final matches = wantedTags.where(tags.contains).toList();
      final ok = operator == 'has_tag' ? matches.isNotEmpty : matches.isEmpty;
      final evidence = operator == 'has_tag'
          ? matches.map((t) => '#$t').join(', ')
          : wantedTags.map((t) => 'нет #$t').join(', ');
      return _MatchResult(ok, ok && evidence.isNotEmpty ? [evidence] : []);
    }
    if (operator == 'in_list' || operator == 'not_in_list') {
      final values = _asValueList(rawExpected)
          .map(_normalize)
          .where((e) => e.isNotEmpty)
          .toList();
      if (values.isEmpty) return const _MatchResult(false, []);
      final actualRaw = input.field(field) ?? '';
      final actualNorm = _normalize(actualRaw);
      final ok = operator == 'in_list'
          ? values.contains(actualNorm)
          : !values.contains(actualNorm);
      final evidence = actualRaw.trim();
      return _MatchResult(ok, ok && evidence.isNotEmpty ? [evidence] : []);
    }
    var actual = input.field(field) ?? '';
    var expected = rawExpected is List
        ? rawExpected.map((e) => e.toString()).toList()
        : [rawExpected.toString()];
    if (_numericOperators.contains(operator)) {
      return _matchNumericOperator(operator, field, expected, actual);
    }
    if (_dateOperators.contains(operator)) {
      return _matchDateOperator(operator, field, expected, input, actual);
    }
    if (field == 'is_archived' || field == 'is_inbox') {
      String boolToken(String raw) => switch (raw.trim().toLowerCase()) {
        '1' || 'true' || 'да' || 'yes' || 'on' || 'в архиве' => '1',
        '0' || 'false' || 'нет' || 'no' || 'off' || 'не в архиве' => '0',
        _ => raw.trim().toLowerCase(),
      };
      actual = boolToken(actual);
      expected = expected.map(boolToken).toList();
    }
    final hay = actual.toLowerCase().replaceAll('ё', 'е');
    bool ok = false;
    String evidence = expected.isEmpty ? '' : expected.first;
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

  _MatchResult _matchNumericOperator(
    String operator,
    String field,
    List<String> expected,
    String actual,
  ) {
    final actualNum = _parseNumber(actual);
    final expectedNum = expected.isEmpty ? null : _parseNumber(expected.first);
    if (actualNum == null || expectedNum == null) {
      return const _MatchResult(false, []);
    }
    final ok = switch (operator) {
      'gt' || 'greater' || '>' => actualNum > expectedNum,
      'gte' || 'greater_or_equal' || '>=' => actualNum >= expectedNum,
      'lt' || 'less' || '<' => actualNum < expectedNum,
      'lte' || 'less_or_equal' || '<=' => actualNum <= expectedNum,
      _ => false,
    };
    return _MatchResult(ok, ok ? ['$field: ${_formatNumber(actualNum)}'] : []);
  }

  _MatchResult _matchDateOperator(
    String operator,
    String field,
    List<String> expected,
    RuleDocumentInput input,
    String actual,
  ) {
    final today = dateOnly(input.now ?? DateTime.now());
    final actualDate = _resolveDate(field, actual, input, today);
    if (actualDate == null) return const _MatchResult(false, []);
    final baseEvidence = '$field: ${formatDate(actualDate)}';
    var evidence = baseEvidence;
    bool ok;
    switch (operator) {
      case 'overdue':
        ok = actualDate.isBefore(today);
      case 'within_days':
        final n = _parseWholeNumber(expected.isEmpty ? '' : expected.first);
        if (n == null || n <= 0) return const _MatchResult(false, []);
        final diff = calendarDaysBetween(today, actualDate);
        ok = diff >= 0 && diff <= n;
        if (ok) {
          evidence = diff == 0
              ? '$baseEvidence (сегодня)'
              : '$baseEvidence (через $diff дн.)';
        }
      case 'before':
      case 'until':
        {
          final target = _parseExpectedDate(expected, today);
          if (target == null) return const _MatchResult(false, []);
          ok = actualDate.isBefore(target);
        }
      case 'after':
      case 'since':
        {
          final target = _parseExpectedDate(expected, today);
          if (target == null) return const _MatchResult(false, []);
          ok = actualDate.isAfter(target);
        }
      case 'on':
      case 'date_equals':
        {
          final target = _parseExpectedDate(expected, today);
          if (target == null) return const _MatchResult(false, []);
          ok =
              actualDate.year == target.year &&
              actualDate.month == target.month &&
              actualDate.day == target.day;
        }
      default:
        ok = false;
    }
    return _MatchResult(ok, ok ? [evidence] : []);
  }

  DateTime? _resolveDate(
    String field,
    String actual,
    RuleDocumentInput input,
    DateTime today,
  ) {
    final direct = _dateField(field, input);
    final parsed = direct ?? parseRuDate(actual, now: today);
    return parsed == null ? null : dateOnly(parsed);
  }

  static DateTime? _dateField(String field, RuleDocumentInput input) {
    switch (field.trim().toLowerCase()) {
      case 'issue_date':
      case 'issued_date':
      case 'document_date':
      case 'date':
        return input.issueDate;
      case 'due_date':
      case 'deadline':
      case 'due':
        return input.dueDate;
    }
    return null;
  }

  DateTime? _parseExpectedDate(List<String> expected, DateTime today) {
    for (final raw in expected) {
      final parsed = parseRuDate(raw.trim(), now: today);
      if (parsed != null) return dateOnly(parsed);
    }
    return null;
  }

  Object _rawExpected(Map<String, dynamic> cond) {
    final direct =
        cond['value'] ?? cond['pattern'] ?? cond['contains'] ?? cond['equals'];
    if (direct != null) return direct;
    for (final key in const [
      'gt',
      'gte',
      'lt',
      'lte',
      'before',
      'until',
      'after',
      'since',
      'on',
      'date_equals',
      'overdue',
      'within_days',
      'has_tag',
      'not_has_tag',
      'in_list',
      'not_in_list',
      'not_contains',
      'starts_with',
      'ends_with',
      'regex',
      'matches',
      'in',
    ]) {
      if (cond.containsKey(key)) return cond[key] ?? '';
    }
    return '';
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
      'gt',
      'gte',
      'lt',
      'lte',
      'before',
      'until',
      'after',
      'since',
      'on',
      'date_equals',
      'overdue',
      'within_days',
      'has_tag',
      'not_has_tag',
      'in_list',
      'not_in_list',
      'not_empty',
      'empty',
      'exists',
    ]) {
      if (cond.containsKey(key)) return key;
    }
    return 'contains';
  }

  /// Expands `{year}`, `{month}`, `{quarter}`, `{day}`, `{issuer}`, `{owner}`,
  /// `{doc_type}`, `{category}`, `{doc_number}` into safe path segments.
  static List<String> templateSegments(
    String template,
    RuleDocumentInput input, {
    DateTime? now,
  }) {
    final date = input.issueDate ?? input.dueDate ?? now ?? DateTime.now();
    String safeOr(String value) {
      final trimmed = value.trim();
      return sanitizeSegment(trimmed.isEmpty ? 'Не указан' : trimmed);
    }

    final replacements = <String, String>{
      '{year}': date.year.toString(),
      '{month}': date.month.toString().padLeft(2, '0'),
      '{quarter}': ((date.month - 1) ~/ 3 + 1).toString(),
      '{day}': date.day.toString().padLeft(2, '0'),
      '{issuer}': safeOr(input.issuer),
      '{owner}': safeOr(input.ownerName),
      '{doc_type}': safeOr(input.docType),
      '{category}': safeOr(input.category),
      '{doc_number}': safeOr(input.docNumber),
    };
    var rendered = template.trim();
    rendered = rendered.replaceAllMapped(
      RegExp(
        r'\{(year|month|quarter|day|issuer|owner|doc_type|category|doc_number)\}',
        caseSensitive: false,
      ),
      (match) {
        final key = '{${match.group(1)!.toLowerCase()}}';
        return replacements[key] ?? match.group(0)!;
      },
    );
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

String _normalize(String raw) => raw.trim().toLowerCase().replaceAll('ё', 'е');

List<String> _asValueList(Object raw) {
  if (raw is List) {
    return raw
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return raw
      .toString()
      .split(RegExp(r'[,\n;]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

double? _parseNumber(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  s = s.replaceAll(RegExp(r'[\s\u00A0\u202F]+'), '').replaceAll(',', '.');
  final value = double.tryParse(s);
  if (value == null || value.isNaN || value.isInfinite) return null;
  return value;
}

int? _parseWholeNumber(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final direct = int.tryParse(text);
  if (direct != null) return direct;
  final parsed = _parseNumber(text);
  if (parsed == null || parsed != parsed.roundToDouble()) return null;
  return parsed.toInt();
}

String _formatNumber(num value) {
  if (value is int) return value.toString();
  if (value.isFinite && value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}

class _MatchResult {
  const _MatchResult(this.matched, this.evidence);
  final bool matched;
  final List<String> evidence;
}
