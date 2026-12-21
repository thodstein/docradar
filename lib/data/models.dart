import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/calendar/traffic_light_evaluator.dart';
import '../core/database/app_database.dart';
import '../core/utils/dr_date.dart';

/// Editable form payload for creating/updating a document card.
class DocumentDraft {
  const DocumentDraft({
    this.workspaceId,
    this.docType = 'standard',
    this.title = '',
    this.docNumber = '',
    this.externalNumber = '',
    this.issuer = '',
    this.ownerName = '',
    this.category = '',
    this.issueDate,
    this.dueDate,
    this.leadTimeDays = 0,
    this.isPerpetual = false,
    this.deadlineMode = 'calendar',
    this.workdaysCount,
    this.bufferDays = const [60, 30, 7, 1],
    this.statusOverride,
    this.recurrenceRule,
    this.estimatedCost,
    this.currency = 'RUB',
    this.physicalLocation = '',
    this.custodyStatus = 'in_storage',
    this.custodyHolder = '',
    this.custodyGivenAt,
    this.custodyReturnDue,
    this.customFields = const {},
    this.notes = '',
    this.isInbox = false,
    this.tags = const [],
  });

  final String? workspaceId;
  final String docType;
  final String title;
  final String docNumber;
  final String externalNumber;
  final String issuer;
  final String ownerName;
  final String category;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final int leadTimeDays;
  final bool isPerpetual;
  final String deadlineMode;
  final int? workdaysCount;
  final List<int> bufferDays;
  final String? statusOverride;
  final String? recurrenceRule;
  final double? estimatedCost;
  final String currency;
  final String physicalLocation;
  final String custodyStatus;
  final String custodyHolder;
  final DateTime? custodyGivenAt;
  final DateTime? custodyReturnDue;
  final Map<String, dynamic> customFields;
  final String notes;
  final bool isInbox;
  final List<String> tags;

  /// Suggests a due date from issue date and a calendar/workdays window.
  DateTime? computeDueDate({required int calendar, required int workdays}) {
    if (issueDate == null) return null;
    if (deadlineMode == 'workdays' && workdays > 0) {
      return null; // computed by repository with the production calendar
    }
    if (calendar > 0) return addCalendarDays(issueDate!, calendar);
    return dueDate;
  }
}

/// A document enriched with its traffic-light result, attachments, tags, etc.
class DocumentView {
  const DocumentView({
    required this.doc,
    required this.workspace,
    required this.traffic,
    this.attachments = const [],
    this.tags = const [],
    this.actionItems = const [],
    this.links = const [],
  });

  final Document doc;
  final Workspace workspace;
  final TrafficResult traffic;
  final List<Attachment> attachments;
  final List<Tag> tags;
  final List<ActionItem> actionItems;
  final List<DocumentLink> links;

  String get id => doc.id;
  String get title => doc.title;
  TrafficStatus get status => traffic.status;
  DateTime? get issueDate => msToDate(doc.issueDate);
  DateTime? get dueDate => msToDate(doc.dueDate);
  int get daysLeft => traffic.daysLeft;
  bool get isInbox => doc.isInbox == 1;

  /// Effective due date used for traffic computations. For prescriptions without
  /// a card-level due date, the earliest open item deadline is used.
  DateTime? get effectiveDueDate {
    final own = msToDate(doc.dueDate);
    if (own != null || doc.docType != 'prescription') return own;
    final open = actionItems.where((a) => a.isDeleted == 0 && a.status != 'done').toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return open.isEmpty ? null : msToDate(open.first.dueDate);
  }

  String get docTypeRu => docTypeTitle(doc.docType);
  String get categoryLabel => (doc.category ?? '').trim().isEmpty ? 'Без категории' : doc.category!.trim();
  String get ownerLabel => (doc.ownerName ?? '').trim().isEmpty ? '—' : doc.ownerName!.trim();
  String get locationLabel => (doc.physicalLocation ?? '').trim().isEmpty ? '—' : doc.physicalLocation!.trim();
  String get tagsLine => tags.map((t) => t.name).join(', ');

  List<int> get bufferDays => decodeBufferDays(doc.bufferDaysJson);

  int get attachmentsCount => attachments.length;
  int get totalPages => attachments.fold<int>(0, (s, a) => s + a.pageCount);
  int get totalAttachmentBytes => attachments.fold<int>(0, (s, a) => s + a.sizeBytes);

  bool get allActionItemsDone =>
      doc.docType == 'prescription' &&
      actionItems.isNotEmpty &&
      actionItems.every((a) => a.status == 'done');

  int get openActionItems => actionItems.where((a) => a.status != 'done').length;
  int get doneActionItems => actionItems.where((a) => a.status == 'done').length;

  DocumentView copyWith({
    Document? doc,
    Workspace? workspace,
    TrafficResult? traffic,
    List<Attachment>? attachments,
    List<Tag>? tags,
    List<ActionItem>? actionItems,
    List<DocumentLink>? links,
  }) =>
      DocumentView(
        doc: doc ?? this.doc,
        workspace: workspace ?? this.workspace,
        traffic: traffic ?? this.traffic,
        attachments: attachments ?? this.attachments,
        tags: tags ?? this.tags,
        actionItems: actionItems ?? this.actionItems,
        links: links ?? this.links,
      );
}

String docTypeTitle(String type) => switch (type) {
      'standard' => 'Документ со сроком',
      'correspondence' => 'Входящее письмо / запрос',
      'prescription' => 'Предписание',
      'recurring' => 'Периодический регламент',
      _ => 'Документ',
    };

String custodyStatusTitle(String status) => switch (status) {
      'in_storage' => 'В архиве / на хранении',
      'on_hand' => 'На руках',
      'submitted' => 'Передан в орган',
      'returned' => 'Возвращён',
      _ => 'На хранении',
    };

List<int> decodeBufferDays(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [60, 30, 7, 1];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      final days = decoded.map((e) => (e as num).toInt()).where((e) => e > 0).toList()
        ..sort((a, b) => b.compareTo(a));
      if (days.isNotEmpty) return days;
    }
  } catch (_) {}
  return const [60, 30, 7, 1];
}

/// Registry filter/sort state.
@immutable
class DocumentFilter {
  const DocumentFilter({
    this.query = '',
    this.statuses = const {},
    this.category,
    this.docType,
    this.workspaceId,
    this.tagId,
    this.owner,
    this.includeDone = false,
    this.includeArchived = false,
    this.onlyInbox = false,
    this.onlyWithDeadline = false,
    this.sort = 'urgency',
  });

  final String query;
  final Set<TrafficStatus> statuses;
  final String? category;
  final String? docType;
  final String? workspaceId;
  final String? tagId;
  final String? owner;
  final bool includeDone;
  final bool includeArchived;
  final bool onlyInbox;
  final bool onlyWithDeadline;

  /// urgency | due | title | created | cost
  final String sort;

  int get activeFiltersCount =>
      statuses.length +
      (category != null ? 1 : 0) +
      (docType != null ? 1 : 0) +
      (workspaceId != null ? 1 : 0) +
      (tagId != null ? 1 : 0) +
      (owner != null ? 1 : 0) +
      (includeDone ? 1 : 0) +
      (includeArchived ? 1 : 0) +
      (onlyWithDeadline ? 1 : 0);

  DocumentFilter copyWith({
    String? query,
    Set<TrafficStatus>? statuses,
    Object? category = _unset,
    Object? docType = _unset,
    Object? workspaceId = _unset,
    Object? tagId = _unset,
    Object? owner = _unset,
    bool? includeDone,
    bool? includeArchived,
    bool? onlyInbox,
    bool? onlyWithDeadline,
    String? sort,
  }) =>
      DocumentFilter(
        query: query ?? this.query,
        statuses: statuses ?? this.statuses,
        category: identical(category, _unset) ? this.category : category as String?,
        docType: identical(docType, _unset) ? this.docType : docType as String?,
        workspaceId: identical(workspaceId, _unset) ? this.workspaceId : workspaceId as String?,
        tagId: identical(tagId, _unset) ? this.tagId : tagId as String?,
        owner: identical(owner, _unset) ? this.owner : owner as String?,
        includeDone: includeDone ?? this.includeDone,
        includeArchived: includeArchived ?? this.includeArchived,
        onlyInbox: onlyInbox ?? this.onlyInbox,
        onlyWithDeadline: onlyWithDeadline ?? this.onlyWithDeadline,
        sort: sort ?? this.sort,
      );

  static const _unset = Object();
}

class DossierRequirementStatus {
  const DossierRequirementStatus({
    required this.requirement,
    this.document,
    this.matchedBy,
    this.isExpired = false,
  });

  final DossierRequirement requirement;
  final DocumentView? document;
  final String? matchedBy;
  final bool isExpired;

  bool get isPresent => document != null && !isExpired;
}

class DossierMatrix {
  const DossierMatrix({required this.dossier, required this.rows, required this.candidateDocuments});
  final Dossier dossier;
  final List<DossierRequirementStatus> rows;
  final List<DocumentView> candidateDocuments;

  int get requiredTotal => rows.where((r) => r.requirement.isMandatory == 1).length;
  int get requiredPresent => rows.where((r) => r.requirement.isMandatory == 1 && r.isPresent).length;
  int get total => rows.length;
  int get present => rows.where((r) => r.isPresent).length;
  double get completeness => requiredTotal == 0 ? 0 : requiredPresent / requiredTotal;
  bool get isComplete => requiredTotal > 0 && requiredPresent == requiredTotal;
}

/// A parsed auto-match rule for dossier requirements.
class AutoMatchRule {
  const AutoMatchRule({this.category, this.docType, this.tag, this.titleContains, this.keyword});
  final String? category;
  final String? docType;
  final String? tag;
  final String? titleContains;
  final String? keyword;

  static AutoMatchRule? tryParse(String? json) {
    if (json == null || json.trim().isEmpty) return null;
    try {
      final map = (jsonDecode(json) as Map).cast<String, dynamic>();
      final rule = AutoMatchRule(
        category: map['category']?.toString(),
        docType: map['doc_type']?.toString(),
        tag: map['tag']?.toString(),
        titleContains: map['title_contains']?.toString(),
        keyword: map['keyword']?.toString(),
      );
      return rule.isEmpty ? null : rule;
    } catch (_) {
      return null;
    }
  }

  bool get isEmpty =>
      (category ?? '').isEmpty &&
      (docType ?? '').isEmpty &&
      (tag ?? '').isEmpty &&
      (titleContains ?? '').isEmpty &&
      (keyword ?? '').isEmpty;

  String toJson() => jsonEncode({
        if ((category ?? '').isNotEmpty) 'category': category,
        if ((docType ?? '').isNotEmpty) 'doc_type': docType,
        if ((tag ?? '').isNotEmpty) 'tag': tag,
        if ((titleContains ?? '').isNotEmpty) 'title_contains': titleContains,
        if ((keyword ?? '').isNotEmpty) 'keyword': keyword,
      });

  String get labelRu => [
        if ((category ?? '').isNotEmpty) 'категория «$category»',
        if ((docType ?? '').isNotEmpty) 'тип «${docTypeTitle(docType!)}»',
        if ((tag ?? '').isNotEmpty) 'тег «$tag»',
        if ((titleContains ?? '').isNotEmpty) 'название содержит «$titleContains»',
        if ((keyword ?? '').isNotEmpty) 'ключевое слово «$keyword»',
      ].join(', ');
}
