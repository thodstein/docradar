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
    this.folderId,
    this.isArchived,
    this.archivedAt,
    this.physicalStatus,
    this.inventoryCode,
    this.retentionUntil,
    this.clearRetention = false,
    this.isLocked,
    this.isPinnedOffline,
    this.autoRoutedRuleId,
    this.routingConfidence,
    this.routingConfirmed,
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

  // Archive module fields. Null on updates / legacy forms means "preserve
  // existing DB value" so older card editors cannot clobber archive state.
  final String? folderId;
  final bool? isArchived;
  final DateTime? archivedAt;
  final String? physicalStatus;
  final String? inventoryCode;
  final DateTime? retentionUntil;
  final bool clearRetention;
  final bool? isLocked;
  final bool? isPinnedOffline;
  final String? autoRoutedRuleId;
  final double? routingConfidence;
  final bool? routingConfirmed;

  /// Suggests a due date from issue date and a calendar/workdays window.
  DateTime? computeDueDate({required int calendar, required int workdays}) {
    if (issueDate == null) return null;
    if (deadlineMode == 'workdays' && workdays > 0) {
      return null; // computed by repository with the production calendar
    }
    if (calendar > 0) return addCalendarDays(issueDate!, calendar);
    return dueDate;
  }

  DocumentDraft copyWith({
    String? workspaceId,
    String? title,
    String? docNumber,
    String? issuer,
    String? category,
    String? ownerName,
    DateTime? issueDate,
    DateTime? dueDate,
    bool clearIssueDate = false,
    bool clearDueDate = false,
    double? estimatedCost,
    String? currency,
    List<int>? bufferDays,
    String? statusOverride,
    String? custodyStatus,
    String? custodyHolder,
    DateTime? custodyGivenAt,
    DateTime? custodyReturnDue,
    bool clearCustody = false,
    String? folderId,
    bool clearFolder = false,
    bool? isArchived,
    DateTime? archivedAt,
    String? physicalStatus,
    String? inventoryCode,
    DateTime? retentionUntil,
    bool clearRetention = false,
    bool? isLocked,
    bool? isPinnedOffline,
    String? autoRoutedRuleId,
    double? routingConfidence,
    bool? routingConfirmed,
  }) => DocumentDraft(
    workspaceId: workspaceId ?? this.workspaceId,
    docType: docType,
    title: title ?? this.title,
    docNumber: docNumber ?? this.docNumber,
    externalNumber: externalNumber,
    issuer: issuer ?? this.issuer,
    ownerName: ownerName ?? this.ownerName,
    category: category ?? this.category,
    issueDate: clearIssueDate ? null : (issueDate ?? this.issueDate),
    dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
    leadTimeDays: leadTimeDays,
    isPerpetual: isPerpetual,
    deadlineMode: deadlineMode,
    workdaysCount: workdaysCount,
    bufferDays: bufferDays ?? this.bufferDays,
    statusOverride: statusOverride ?? this.statusOverride,
    recurrenceRule: recurrenceRule,
    estimatedCost: estimatedCost ?? this.estimatedCost,
    currency: currency ?? this.currency,
    physicalLocation: physicalLocation,
    custodyStatus: clearCustody
        ? 'in_storage'
        : (custodyStatus ?? this.custodyStatus),
    custodyHolder: clearCustody ? '' : (custodyHolder ?? this.custodyHolder),
    custodyGivenAt: clearCustody
        ? null
        : (custodyGivenAt ?? this.custodyGivenAt),
    custodyReturnDue: clearCustody
        ? null
        : (custodyReturnDue ?? this.custodyReturnDue),
    customFields: customFields,
    notes: notes,
    isInbox: isInbox,
    tags: tags,
    folderId: clearFolder ? null : (folderId ?? this.folderId),
    isArchived: isArchived ?? this.isArchived,
    archivedAt: archivedAt ?? this.archivedAt,
    physicalStatus: physicalStatus ?? this.physicalStatus,
    inventoryCode: inventoryCode ?? this.inventoryCode,
    retentionUntil: clearRetention
        ? null
        : (retentionUntil ?? this.retentionUntil),
    clearRetention: clearRetention || this.clearRetention,
    isLocked: isLocked ?? this.isLocked,
    isPinnedOffline: isPinnedOffline ?? this.isPinnedOffline,
    autoRoutedRuleId: autoRoutedRuleId ?? this.autoRoutedRuleId,
    routingConfidence: routingConfidence ?? this.routingConfidence,
    routingConfirmed: routingConfirmed ?? this.routingConfirmed,
  );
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
    final open =
        actionItems
            .where((a) => a.isDeleted == 0 && a.status != 'done')
            .toList()
          ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return open.isEmpty ? null : msToDate(open.first.dueDate);
  }

  String get docTypeRu => docTypeTitle(doc.docType);
  String get categoryLabel => (doc.category ?? '').trim().isEmpty
      ? 'Без категории'
      : doc.category!.trim();
  String get ownerLabel =>
      (doc.ownerName ?? '').trim().isEmpty ? '—' : doc.ownerName!.trim();
  String get locationLabel => (doc.physicalLocation ?? '').trim().isEmpty
      ? '—'
      : doc.physicalLocation!.trim();
  String get tagsLine => tags.map((t) => t.name).join(', ');

  List<int> get bufferDays => decodeBufferDays(doc.bufferDaysJson);

  int get attachmentsCount => attachments.length;
  int get totalPages => attachments.fold<int>(0, (s, a) => s + a.pageCount);
  int get totalAttachmentBytes =>
      attachments.fold<int>(0, (s, a) => s + a.sizeBytes);

  bool get allActionItemsDone =>
      doc.docType == 'prescription' &&
      actionItems.isNotEmpty &&
      actionItems.every((a) => a.status == 'done');

  // Archive module projections (kept as getters to avoid breaking existing
  // DocumentView construction in tests and callers).
  String? get folderId => doc.folderId;
  bool get isArchived =>
      doc.isArchived == 1 || traffic.status == TrafficStatus.archived;
  bool get isLocked => doc.isLocked == 1;
  bool get isPinnedOffline => doc.isPinnedOffline == 1;

  /// Financial calendar amount/currency (E4.3), falling back to the legacy
  /// estimatedCost/currency columns for cards saved by older builds.
  double? get effectiveCost => doc.costAmount ?? doc.estimatedCost;
  String get effectiveCurrency {
    final code =
        (doc.costCurrency.trim().isNotEmpty ? doc.costCurrency : doc.currency)
            .trim()
            .toUpperCase();
    return code.isEmpty ? 'RUB' : code;
  }

  String get physicalStatus => doc.physicalStatus;
  String get inventoryCode => doc.inventoryCode ?? '';
  DateTime? get retentionUntil => msToDate(doc.retentionUntil);
  String? get autoRoutedRuleId => doc.autoRoutedRuleId;
  double? get routingConfidence => doc.routingConfidence;
  bool get routingConfirmed => doc.routingConfirmed == 1;

  bool get isRetentionDue {
    final until = retentionUntil;
    if (until == null) return false;
    return !until.isAfter(DateTime.now());
  }

  int get openActionItems =>
      actionItems.where((a) => a.status != 'done').length;
  int get doneActionItems =>
      actionItems.where((a) => a.status == 'done').length;

  /// Attachments with the `proof` role (acts, letters, photo reports).
  List<Attachment> get proofAttachments =>
      attachments.where((a) => a.role == 'proof' && a.isDeleted == 0).toList();

  List<Attachment> attachmentsForItem(String itemId) => attachments
      .where((a) => a.actionItemId == itemId && a.isDeleted == 0)
      .toList();

  bool get isHandedOut => doc.custodyStatus == 'handed_out';
  DateTime? get custodyReturnDate => msToDate(doc.custodyReturnDue);

  /// Whether the paper original is handed out and its return date has passed.
  bool isCustodyReturnOverdue(DateTime today) {
    if (!isHandedOut) return false;
    final due = custodyReturnDate;
    if (due == null) return false;
    return calendarDaysBetween(today, due) < 0;
  }

  /// Whether the submission window (lead-time) is active for an active card.
  bool get inSubmissionWindow => traffic.submissionWindowTriggered;

  DocumentView copyWith({
    Document? doc,
    Workspace? workspace,
    TrafficResult? traffic,
    List<Attachment>? attachments,
    List<Tag>? tags,
    List<ActionItem>? actionItems,
    List<DocumentLink>? links,
  }) => DocumentView(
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
  'contract' => 'Договор / контракт',
  'recurring' => 'Периодический регламент',
  _ => 'Документ',
};

/// Retention policy for soft-deleted documents (tombstones + orphan blobs)
/// in the Trash, per section 9.3 of the specification.
class TrashPolicy {
  TrashPolicy._();
  static const int retentionDays = 90;
  static const List<int> retentionChoices = [30, 90, 0];

  static String labelFor(int days) => switch (days) {
    30 => '30 дней',
    90 => '90 дней',
    0 => 'Никогда',
    _ => '$days дней',
  };

  /// Human-readable retention clause for delete confirmation dialogs.
  static String periodFor(int days) =>
      days <= 0 ? 'до ручной очистки корзины' : 'в течение $days дней';

  /// Whether a soft-deleted timestamp is older than the configured retention.
  static bool isExpired(
    int deletedAtMs,
    DateTime today, {
    required int retentionDays,
  }) {
    if (retentionDays <= 0) return false;
    final deleted = DateTime.fromMillisecondsSinceEpoch(deletedAtMs);
    final d = DateTime(deleted.year, deleted.month, deleted.day);
    final t = DateTime(today.year, today.month, today.day);
    return t.difference(d).inDays >= retentionDays;
  }
}

String custodyStatusTitle(String status) => switch (status) {
  'in_storage' => 'На месте (в архиве)',
  'handed_out' => 'Выдан',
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
      final days =
          decoded.map((e) => (e as num).toInt()).where((e) => e > 0).toList()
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
    this.costWindowDays,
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

  /// Financial calendar window (30 / 90 / 365 days): only documents with a
  /// positive cost and a due date inside the window.
  final int? costWindowDays;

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
      (onlyInbox ? 1 : 0) +
      (onlyWithDeadline ? 1 : 0) +
      (costWindowDays != null ? 1 : 0);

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
    Object? costWindowDays = _unset,
    String? sort,
  }) => DocumentFilter(
    query: query ?? this.query,
    statuses: statuses ?? this.statuses,
    category: identical(category, _unset) ? this.category : category as String?,
    docType: identical(docType, _unset) ? this.docType : docType as String?,
    workspaceId: identical(workspaceId, _unset)
        ? this.workspaceId
        : workspaceId as String?,
    tagId: identical(tagId, _unset) ? this.tagId : tagId as String?,
    owner: identical(owner, _unset) ? this.owner : owner as String?,
    includeDone: includeDone ?? this.includeDone,
    includeArchived: includeArchived ?? this.includeArchived,
    onlyInbox: onlyInbox ?? this.onlyInbox,
    onlyWithDeadline: onlyWithDeadline ?? this.onlyWithDeadline,
    costWindowDays: identical(costWindowDays, _unset)
        ? this.costWindowDays
        : costWindowDays as int?,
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
  const DossierMatrix({
    required this.dossier,
    required this.rows,
    required this.candidateDocuments,
  });
  final Dossier dossier;
  final List<DossierRequirementStatus> rows;
  final List<DocumentView> candidateDocuments;

  int get requiredTotal =>
      rows.where((r) => r.requirement.isMandatory == 1).length;
  int get requiredPresent =>
      rows.where((r) => r.requirement.isMandatory == 1 && r.isPresent).length;
  int get total => rows.length;
  int get present => rows.where((r) => r.isPresent).length;
  double get completeness =>
      requiredTotal == 0 ? 0 : requiredPresent / requiredTotal;
  bool get isComplete => requiredTotal > 0 && requiredPresent == requiredTotal;
}

/// One action item parsed from a multi-line bulk paste.
class ParsedActionItem {
  const ParsedActionItem({this.itemNumber, required this.description});
  final String? itemNumber;
  final String description;
}

/// Parses a multi-line prescription text into action items. Recognises
/// numbering such as `1.`, `1.2.`, `п. 3`, `№ 4` and keeps unnumbered lines
/// as separate items (empty lines are ignored).
List<ParsedActionItem> parseBulkActionItems(String raw) {
  final out = <ParsedActionItem>[];
  final numberPattern = RegExp(
    r'^\s*(?:п\.?\s*|пункт\s*|№\s*)?(\d+(?:\.\d+)*)[.)]?\s+(.+)$',
    caseSensitive: false,
  );
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final m = numberPattern.firstMatch(text);
    if (m != null) {
      out.add(
        ParsedActionItem(
          itemNumber: m.group(1),
          description: m.group(2)!.trim(),
        ),
      );
    } else {
      out.add(
        ParsedActionItem(
          description: text.replaceFirst(RegExp(r'^[-–—•*]\s*'), '').trim(),
        ),
      );
    }
  }
  return out.where((e) => e.description.isNotEmpty).toList();
}

/// A parsed auto-match rule for dossier requirements.
class AutoMatchRule {
  const AutoMatchRule({
    this.category,
    this.docType,
    this.tag,
    this.titleContains,
    this.keyword,
  });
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
