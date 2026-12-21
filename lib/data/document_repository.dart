import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart' as d;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/calendar/traffic_light_evaluator.dart';
import '../core/calendar/workday_calculator.dart';
import '../core/crypto/blob_store.dart';
import '../core/crypto/crypto_service.dart';
import '../core/database/app_database.dart';
import '../core/sync/hlc_clock.dart';
import '../core/utils/dr_date.dart';
import '../core/utils/safe_log.dart';
import 'models.dart';

class AttachmentAddResult {
  const AttachmentAddResult({this.attachment, this.duplicateAttachment, this.duplicateView});
  final Attachment? attachment;
  final Attachment? duplicateAttachment;
  final DocumentView? duplicateView;
  bool get isDuplicate => duplicateAttachment != null;
}

class DossierTemplateDef {
  const DossierTemplateDef({required this.id, required this.name, required this.description, required this.items});
  final String id;
  final String name;
  final String description;
  final List<DossierTemplateItem> items;
}

class DossierTemplateItem {
  const DossierTemplateItem(this.title, {this.rule, this.mandatory = true});
  final String title;
  final String? rule;
  final bool mandatory;
}

/// Offline repository over [AppDatabase] for documents, attachments, dossiers,
/// audit trail and the sync changelog. Every mutation ticks the HLC clock,
/// appends a changelog snapshot (so other devices can merge it) and emits
/// [notifyListeners].
class VaultRepository extends ChangeNotifier {
  VaultRepository({
    required this.db,
    required this.blobs,
    required this.crypto,
    required this.dek,
    required this.clock,
    required this.deviceId,
    required this.calendar,
    DateTime Function()? now,
    Uuid? uuid,
  })  : _now = now ?? DateTime.now,
        _uuid = uuid ?? const Uuid();

  final AppDatabase db;
  final BlobStore blobs;
  final CryptoService crypto;
  final Uint8List dek;
  final HlcClock clock;
  final String deviceId;
  final WorkdayCalculator calendar;
  final DateTime Function() _now;
  final Uuid _uuid;

  /// Local calendar date used by the traffic-light engine. Overridable in tests.
  DateTime Function() todayProvider = () => dateOnly(DateTime.now());

  int get _nowMs => _now().millisecondsSinceEpoch;
  String get _todayClock => clock.tick();
  DateTime get today => todayProvider();

  static const defaultBuffers = [60, 30, 7, 1];

  static const dossierTemplates = <DossierTemplateDef>[
    DossierTemplateDef(
      id: 'vehicle',
      name: 'Водитель транспортного средства',
      description: 'Документы водителя и автомобиля для проверки ГИБДД и выезда.',
      items: [
        DossierTemplateItem('Водительское удостоверение', rule: '{"keyword":"водительск"}'),
        DossierTemplateItem('Полис ОСАГО / КАСКО', rule: '{"keyword":"осаго"}'),
        DossierTemplateItem('Медицинская справка', rule: '{"keyword":"медицинск"}'),
        DossierTemplateItem('Договор / доверенность', rule: '{"keyword":"доверенност"}'),
        DossierTemplateItem('Удостоверение / аттестация', rule: '{"keyword":"аттестац"}', mandatory: false),
      ],
    ),
    DossierTemplateDef(
      id: 'fire_safety',
      name: 'Пожарная безопасность',
      description: 'Комплект организации по пожарной безопасности.',
      items: [
        DossierTemplateItem('Договор на обслуживание сигнализации', rule: '{"keyword":"пожарн"}'),
        DossierTemplateItem('План эвакуации', rule: '{"keyword":"эвакуац"}'),
        DossierTemplateItem('Приказ о противопожарном режиме', rule: '{"keyword":"противопожарн"}'),
        DossierTemplateItem('Обучение / удостоверение по ПБ', rule: '{"keyword":"пожарно-техническ"}'),
        DossierTemplateItem('Журнал учёта огнетушителей', rule: '{"keyword":"огнетушител"}', mandatory: false),
      ],
    ),
    DossierTemplateDef(
      id: 'labor_safety',
      name: 'Охрана труда',
      description: 'Документы по охране труда сотрудников.',
      items: [
        DossierTemplateItem('Удостоверение по охране труда', rule: '{"keyword":"охране труда"}'),
        DossierTemplateItem('Протокол проверки знаний', rule: '{"keyword":"аттестац"}'),
        DossierTemplateItem('Медицинский осмотр', rule: '{"keyword":"медицинск"}'),
        DossierTemplateItem('СИЗ / средства защиты', rule: '{"keyword":"средства"}', mandatory: false),
        DossierTemplateItem('Предписание по охране труда', rule: '{"doc_type":"prescription"}', mandatory: false),
      ],
    ),
    DossierTemplateDef(
      id: 'personal',
      name: 'Личные документы',
      description: 'Базовый комплект личных документов.',
      items: [
        DossierTemplateItem('Паспорт гражданина РФ', rule: '{"keyword":"паспорт"}'),
        DossierTemplateItem('Заграничный паспорт', rule: '{"keyword":"заграничн"}'),
        DossierTemplateItem('СНИЛС / ИНН', rule: '{"keyword":"снилс"}', mandatory: false),
        DossierTemplateItem('Полис ОМС', rule: '{"keyword":"полис омс"}', mandatory: false),
      ],
    ),
    DossierTemplateDef(
      id: 'contractor',
      name: 'Договорной пакет контрагента',
      description: 'Комплект документов для проверки контрагента.',
      items: [
        DossierTemplateItem('Договор', rule: '{"keyword":"договор"}'),
        DossierTemplateItem('Доверенность', rule: '{"keyword":"доверенност"}', mandatory: false),
        DossierTemplateItem('Лицензия / допуск', rule: '{"keyword":"лицензи"}', mandatory: false),
        DossierTemplateItem('Акты и приложения', rule: '{"keyword":"акт"}', mandatory: false),
      ],
    ),
  ];

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<void> _logChange(String entityType, String entityId, {required String table, required List<String> pk, required List<Object?> pkValues, String operation = 'upsert'}) async {
    try {
      final where = pk.map((k) => '$k = ?').join(' AND ');
      final rows = await db.customSelect('SELECT * FROM $table WHERE $where LIMIT 1', variables: pkValues.map((v) => d.Variable(v)).toList()).get();
      if (rows.isEmpty) return;
      final payload = <String, dynamic>{};
      rows.first.data.forEach((key, value) {
        if (value is Uint8List) {
          payload[key] = base64Encode(value);
        } else if (value is BigInt) {
          payload[key] = value.toInt();
        } else {
          payload[key] = value;
        }
      });
      await db.into(db.syncChangelogs).insert(
            SyncChangelogsCompanion.insert(
              hlcTs: _todayClock,
              entityType: entityType,
              entityId: entityId,
              operation: operation,
              payloadJson: jsonEncode(payload),
              originDeviceId: deviceId,
            ),
            mode: d.InsertMode.insertOrIgnore,
          );
    } catch (e) {
      SafeLog.warn('Changelog append failed for $entityType', name: 'repo');
    }
  }

  Future<void> _logDocument(String id, {String operation = 'upsert'}) =>
      _logChange('document', id, table: 'documents', pk: ['id'], pkValues: [id], operation: operation);

  Future<void> _audit(String documentId, String eventType, {String? actionItemId, Map<String, dynamic> payload = const {}}) async {
    final id = _uuid.v4();
    final ts = _nowMs;
    await db.into(db.auditEntries).insert(AuditEntriesCompanion.insert(
          id: id,
          documentId: documentId,
          actionItemId: d.Value(actionItemId),
          eventType: eventType,
          payloadJson: d.Value(jsonEncode(payload)),
          hlcUpdatedAt: _todayClock,
          originDeviceId: deviceId,
          createdAt: ts,
        ));
  }

  Future<void> _reindex(String docId) async {
    try {
      await db.reindexDocument(docId);
    } catch (e) {
      SafeLog.warn('FTS reindex failed', name: 'repo');
    }
  }

  void _changed() => notifyListeners();

  /// Called after entries from another device were merged into the database
  /// (by the LAN sync server or client), so listeners reload their views.
  void notifyExternalChange() => _changed();

  // ---------------------------------------------------------------------------
  // Workspaces
  // ---------------------------------------------------------------------------

  Future<List<Workspace>> workspaces({bool includeDeleted = false}) async {
    final all = await (db.select(db.workspaces)..orderBy([(t) => d.OrderingTerm.asc(t.sortOrder)])).get();
    return includeDeleted ? all : all.where((w) => w.isDeleted == 0).toList();
  }

  Future<void> ensureDefaultWorkspaces() async {
    final existing = await workspaces();
    if (existing.isNotEmpty) return;
    await createWorkspace('Личное', icon: 'home', colorHex: '#0F766E');
    await createWorkspace('Работа', icon: 'work', colorHex: '#1D4ED8');
  }

  Future<Workspace> createWorkspace(String name, {String? icon, String? colorHex}) async {
    final id = _uuid.v4();
    final ts = _nowMs;
    final all = await workspaces(includeDeleted: true);
    final hlc = _todayClock;
    await db.into(db.workspaces).insert(WorkspacesCompanion.insert(
          id: id,
          name: name.trim(),
          icon: d.Value(icon),
          colorHex: d.Value(colorHex),
          sortOrder: d.Value(all.length),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          updatedAt: ts,
        ));
    await _logChange('workspace', id, table: 'workspaces', pk: ['id'], pkValues: [id]);
    _changed();
    return (await (db.select(db.workspaces)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateWorkspace(String id, {String? name, String? icon, String? colorHex}) async {
    final hlc = _todayClock;
    await (db.update(db.workspaces)..where((t) => t.id.equals(id))).write(WorkspacesCompanion(
          name: name == null ? const d.Value.absent() : d.Value(name.trim()),
          icon: icon == null ? const d.Value.absent() : d.Value(icon),
          colorHex: colorHex == null ? const d.Value.absent() : d.Value(colorHex),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('workspace', id, table: 'workspaces', pk: ['id'], pkValues: [id]);
    _changed();
  }

  Future<void> softDeleteWorkspace(String id) async {
    final docsIn = await (db.select(db.documents)..where((t) => t.workspaceId.equals(id) & t.isDeleted.equals(0))).get();
    if (docsIn.isNotEmpty) {
      throw StateError('В папке ещё есть документы (${docsIn.length}). Перенесите их в другую папку.');
    }
    final remaining = (await workspaces()).where((w) => w.id != id).toList();
    if (remaining.isEmpty) throw StateError('Нельзя удалить единственную папку.');
    final hlc = _todayClock;
    await (db.update(db.workspaces)..where((t) => t.id.equals(id))).write(WorkspacesCompanion(
          isDeleted: const d.Value(1),
          deletedAt: d.Value(_nowMs),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('workspace', id, table: 'workspaces', pk: ['id'], pkValues: [id], operation: 'delete');
    _changed();
  }

  Future<String> defaultWorkspaceId() async {
    await ensureDefaultWorkspaces();
    return (await workspaces()).first.id;
  }

  // ---------------------------------------------------------------------------
  // Traffic evaluation
  // ---------------------------------------------------------------------------

  TrafficResult evaluateDocument(Document doc, List<ActionItem> actionItems) {
    final activeActions = actionItems.where((a) => a.isDeleted == 0).toList();
    DateTime? due = msToDate(doc.dueDate);
    if (due == null && doc.docType == 'prescription' && activeActions.isNotEmpty) {
      final open = activeActions.where((a) => a.status != 'done').map((a) => a.dueDate).toList()..sort();
      if (open.isNotEmpty) due = msToDate(open.first);
    }
    final allDone = doc.docType == 'prescription' && activeActions.isNotEmpty && activeActions.every((a) => a.status == 'done');
    return TrafficLightEvaluator(calendar: calendar).evaluate(
      today: today,
      dueDate: due,
      isPerpetual: doc.isPerpetual == 1,
      statusOverride: doc.statusOverride,
      leadTimeDays: doc.leadTimeDays,
      bufferDays: decodeBufferDays(doc.bufferDaysJson),
      deadlineMode: doc.deadlineMode,
      allActionItemsDone: allDone,
    );
  }

  /// Computes a due date from the issue date using the RU production calendar.
  DateTime? computeDueDate(DateTime? issue, {required String mode, int? calendarDays, int? workdaysCount}) {
    if (issue == null) return null;
    if (mode == 'workdays' && (workdaysCount ?? 0) > 0) {
      return calendar.addWorkdays(issue, workdaysCount!);
    }
    if ((calendarDays ?? 0) > 0) return addCalendarDays(issue, calendarDays!);
    return null;
  }

  // ---------------------------------------------------------------------------
  // Documents
  // ---------------------------------------------------------------------------

  List<Attachment> _activeAttachments(Iterable<Attachment> all, String docId) {
    final list = all.where((a) => a.documentId == docId && a.isDeleted == 0).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
      });
    return list;
  }

  DocumentView _buildView({
    required Document doc,
    required Workspace? workspace,
    required Iterable<Attachment> attachments,
    required Iterable<ActionItem> actions,
    required Iterable<Tag> tags,
    required Map<String, Set<String>> docTagIds,
    required List<DocumentLink> links,
  }) {
    final docActions = actions.where((a) => a.documentId == doc.id && a.isDeleted == 0).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.dueDate.compareTo(b.dueDate);
      });
    final tagById = {for (final t in tags) t.id: t};
    final docTags = (docTagIds[doc.id] ?? const <String>{})
        .map((id) => tagById[id])
        .whereType<Tag>()
        .where((t) => t.isDeleted == 0)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final fallbackWorkspace = workspace ??
        Workspace(
          id: doc.workspaceId,
          name: 'Папка',
          isPrivate: 0,
          sortOrder: 0,
          isDeleted: 0,
          hlcUpdatedAt: '',
          originDeviceId: '',
          fieldHlcsJson: '{}',
          updatedAt: 0,
        );
    return DocumentView(
      doc: doc,
      workspace: fallbackWorkspace,
      traffic: evaluateDocument(doc, docActions),
      attachments: _activeAttachments(attachments, doc.id),
      tags: docTags,
      actionItems: docActions,
      links: links.where((l) => l.isDeleted == 0 && (l.sourceDocId == doc.id || l.targetDocId == doc.id)).toList(),
    );
  }

  Future<List<DocumentView>> loadAllViews({bool includeDeleted = false}) async {
    final docs = await db.select(db.documents).get();
    final wsList = await db.select(db.workspaces).get();
    final wsById = {for (final w in wsList) w.id: w};
    final attachments = await db.select(db.attachments).get();
    final actions = await db.select(db.actionItems).get();
    final tags = await db.select(db.tags).get();
    final docTags = await db.select(db.documentTags).get();
    final links = await db.select(db.documentLinks).get();
    final docTagIds = <String, Set<String>>{};
    for (final dt in docTags) {
      if (dt.isDeleted != 0) continue;
      docTagIds.putIfAbsent(dt.documentId, () => <String>{}).add(dt.tagId);
    }
    final views = <DocumentView>[];
    for (final doc in docs) {
      if (!includeDeleted && doc.isDeleted != 0) continue;
      views.add(_buildView(
        doc: doc,
        workspace: wsById[doc.workspaceId],
        attachments: attachments,
        actions: actions,
        tags: tags,
        docTagIds: docTagIds,
        links: links,
      ));
    }
    return views;
  }

  Future<DocumentView?> loadView(String id) async {
    final doc = await (db.select(db.documents)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (doc == null) return null;
    final ws = await (db.select(db.workspaces)..where((t) => t.id.equals(doc.workspaceId))).getSingleOrNull();
    final attachments = await db.select(db.attachments).get();
    final actions = await db.select(db.actionItems).get();
    final tags = await db.select(db.tags).get();
    final docTags = await (db.select(db.documentTags)..where((t) => t.documentId.equals(id))).get();
    final links = await db.select(db.documentLinks).get();
    final docTagIds = <String, Set<String>>{
      id: docTags.where((dt) => dt.isDeleted == 0).map((dt) => dt.tagId).toSet(),
    };
    return _buildView(
      doc: doc,
      workspace: ws,
      attachments: attachments,
      actions: actions,
      tags: tags,
      docTagIds: docTagIds,
      links: links,
    );
  }

  Future<List<DocumentView>> loadTrash() async {
    final all = await loadAllViews(includeDeleted: true);
    return all.where((v) => v.doc.isDeleted == 1).toList()..sort((a, b) => (b.doc.deletedAt ?? 0).compareTo(a.doc.deletedAt ?? 0));
  }

  Future<DocumentView> createDocument(DocumentDraft draft, {bool isInbox = false}) async {
    final workspaceId = draft.workspaceId ?? await defaultWorkspaceId();
    final id = _uuid.v4();
    final ts = _nowMs;
    final hlc = _todayClock;
    final title = draft.title.trim().isEmpty ? 'Документ без названия' : draft.title.trim();
    final buffers = (draft.bufferDays.isEmpty ? defaultBuffers : [...draft.bufferDays])..sort((a, b) => b.compareTo(a));
    await db.into(db.documents).insert(DocumentsCompanion.insert(
          id: id,
          workspaceId: workspaceId,
          docType: draft.docType,
          title: title,
          docNumber: d.Value(_emptyToNull(draft.docNumber)),
          externalNumber: d.Value(_emptyToNull(draft.externalNumber)),
          issuer: d.Value(_emptyToNull(draft.issuer)),
          ownerName: d.Value(_emptyToNull(draft.ownerName)),
          category: d.Value(_emptyToNull(draft.category)),
          issueDate: d.Value(draft.issueDate == null ? null : dateToMs(draft.issueDate!)),
          dueDate: d.Value(draft.dueDate == null ? null : dateToMs(draft.dueDate!)),
          leadTimeDays: d.Value(draft.leadTimeDays),
          isPerpetual: d.Value(draft.isPerpetual ? 1 : 0),
          deadlineMode: d.Value(draft.deadlineMode),
          workdaysCount: d.Value(draft.workdaysCount),
          bufferDaysJson: d.Value(jsonEncode(buffers)),
          statusOverride: d.Value(_emptyToNull(draft.statusOverride)),
          recurrenceRule: d.Value(_emptyToNull(draft.recurrenceRule)),
          estimatedCost: d.Value(draft.estimatedCost),
          currency: d.Value(draft.currency),
          physicalLocation: d.Value(_emptyToNull(draft.physicalLocation)),
          custodyStatus: d.Value(draft.custodyStatus),
          custodyHolder: d.Value(_emptyToNull(draft.custodyHolder)),
          custodyGivenAt: d.Value(draft.custodyGivenAt == null ? null : dateToMs(draft.custodyGivenAt!)),
          custodyReturnDue: d.Value(draft.custodyReturnDue == null ? null : dateToMs(draft.custodyReturnDue!)),
          customFieldsJson: d.Value(jsonEncode(draft.customFields)),
          notes: d.Value(_emptyToNull(draft.notes)),
          isInbox: d.Value(isInbox || draft.isInbox ? 1 : 0),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          createdAt: ts,
          updatedAt: ts,
        ));
    await _audit(id, isInbox || draft.isInbox ? 'received' : 'created', payload: {'title': title});
    if (draft.tags.isNotEmpty) {
      await setDocumentTags(id, draft.tags, silent: true);
    }
    await _logDocument(id);
    await _reindex(id);
    _changed();
    return (await loadView(id))!;
  }

  Future<DocumentView> updateDocument(String id, DocumentDraft draft) async {
    final existing = await (db.select(db.documents)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError('Документ не найден.');
    final hlc = _todayClock;
    final buffers = (draft.bufferDays.isEmpty ? defaultBuffers : [...draft.bufferDays])..sort((a, b) => b.compareTo(a));
    final workspaceId = draft.workspaceId ?? existing.workspaceId;
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(DocumentsCompanion(
          workspaceId: d.Value(workspaceId),
          docType: d.Value(draft.docType),
          title: d.Value(draft.title.trim().isEmpty ? existing.title : draft.title.trim()),
          docNumber: d.Value(_emptyToNull(draft.docNumber)),
          externalNumber: d.Value(_emptyToNull(draft.externalNumber)),
          issuer: d.Value(_emptyToNull(draft.issuer)),
          ownerName: d.Value(_emptyToNull(draft.ownerName)),
          category: d.Value(_emptyToNull(draft.category)),
          issueDate: d.Value(draft.issueDate == null ? null : dateToMs(draft.issueDate!)),
          dueDate: d.Value(draft.dueDate == null ? null : dateToMs(draft.dueDate!)),
          leadTimeDays: d.Value(draft.leadTimeDays),
          isPerpetual: d.Value(draft.isPerpetual ? 1 : 0),
          deadlineMode: d.Value(draft.deadlineMode),
          workdaysCount: d.Value(draft.workdaysCount),
          bufferDaysJson: d.Value(jsonEncode(buffers)),
          statusOverride: d.Value(_emptyToNull(draft.statusOverride)),
          recurrenceRule: d.Value(_emptyToNull(draft.recurrenceRule)),
          estimatedCost: d.Value(draft.estimatedCost),
          currency: d.Value(draft.currency),
          physicalLocation: d.Value(_emptyToNull(draft.physicalLocation)),
          custodyStatus: d.Value(draft.custodyStatus),
          custodyHolder: d.Value(_emptyToNull(draft.custodyHolder)),
          custodyGivenAt: d.Value(draft.custodyGivenAt == null ? null : dateToMs(draft.custodyGivenAt!)),
          custodyReturnDue: d.Value(draft.custodyReturnDue == null ? null : dateToMs(draft.custodyReturnDue!)),
          customFieldsJson: d.Value(jsonEncode(draft.customFields)),
          notes: d.Value(_emptyToNull(draft.notes)),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await setDocumentTags(id, draft.tags, silent: true);
    await _audit(id, 'updated');
    await _logDocument(id);
    await _reindex(id);
    _changed();
    return (await loadView(id))!;
  }

  Future<void> patchDocument(
    String id,
    DocumentsCompanion changes, {
    String? auditEvent,
    Map<String, dynamic> auditPayload = const {},
  }) async {
    final hlc = _todayClock;
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(changes.copyWith(
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    if (auditEvent != null) await _audit(id, auditEvent, payload: auditPayload);
    await _logDocument(id);
    await _reindex(id);
    _changed();
  }

  Future<void> setStatusOverride(String id, String? override) =>
      patchDocument(id, DocumentsCompanion(statusOverride: d.Value(override)), auditEvent: 'status_changed', auditPayload: {'status_override': override});

  Future<void> markinWork(String id) => setStatusOverride(id, 'in_progress');
  Future<void> markDone(String id) => setStatusOverride(id, 'done');
  Future<void> archiveDocument(String id) => setStatusOverride(id, 'archived');
  Future<void> returnToWork(String id) => setStatusOverride(id, null);

  Future<void> markInboxProcessed(String id) =>
      patchDocument(id, const DocumentsCompanion(isInbox: d.Value(0)), auditEvent: 'inbox_processed');

  Future<void> snoozeDueDate(String id, DateTime newDue) => patchDocument(
        id,
        DocumentsCompanion(dueDate: d.Value(dateToMs(newDue))),
        auditEvent: 'due_date_changed',
        auditPayload: {'due_date': formatIsoDate(newDue)},
      );

  Future<void> softDeleteDocument(String id) async {
    final hlc = _todayClock;
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(DocumentsCompanion(
          isDeleted: const d.Value(1),
          deletedAt: d.Value(_nowMs),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _audit(id, 'deleted');
    await _logDocument(id, operation: 'delete');
    await _reindex(id);
    _changed();
  }

  Future<void> restoreDocument(String id) async {
    final hlc = _todayClock;
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(DocumentsCompanion(
          isDeleted: const d.Value(0),
          deletedAt: const d.Value(null),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _audit(id, 'restored');
    await _logDocument(id);
    await _reindex(id);
    _changed();
  }

  /// Permanently removes a document, its attachments, blobs, items and logs.
  Future<void> purgeDocument(String id) async {
    final atts = await (db.select(db.attachments)..where((t) => t.documentId.equals(id))).get();
    for (final att in atts) {
      await _deleteBlobIfUnreferenced(att.blobUuid, excludingAttachmentId: att.id);
      if ((att.thumbBlobUuid ?? '').isNotEmpty) {
        await _deleteBlobIfUnreferenced(att.thumbBlobUuid!, excludingAttachmentId: att.id);
      }
    }
    await db.removeFromFts(id);
    await (db.delete(db.attachments)..where((t) => t.documentId.equals(id))).go();
    await (db.delete(db.actionItems)..where((t) => t.documentId.equals(id))).go();
    await (db.delete(db.documentTags)..where((t) => t.documentId.equals(id))).go();
    await (db.delete(db.auditEntries)..where((t) => t.documentId.equals(id))).go();
    await (db.delete(db.documentLinks)..where((t) => t.sourceDocId.equals(id) | t.targetDocId.equals(id))).go();
    await (db.update(db.dossierRequirements)..where((t) => t.linkedDocumentId.equals(id))).write(const DossierRequirementsCompanion(linkedDocumentId: d.Value(null)));
    await (db.delete(db.documents)..where((t) => t.id.equals(id))).go();
    _changed();
  }

  Future<int> purgeExpiredTrash({int olderThanDays = 30}) async {
    final cutoff = _nowMs - olderThanDays * 24 * 3600 * 1000;
    final deleted = await (db.select(db.documents)..where((t) => t.isDeleted.equals(1))).get();
    var removed = 0;
    for (final doc in deleted) {
      if ((doc.deletedAt ?? 0) <= cutoff) {
        await purgeDocument(doc.id);
        removed++;
      }
    }
    return removed;
  }

  Future<int> emptyTrash() async {
    final deleted = await (db.select(db.documents)..where((t) => t.isDeleted.equals(1))).get();
    for (final doc in deleted) {
      await purgeDocument(doc.id);
    }
    return deleted.length;
  }

  Future<DocumentView> duplicateDocument(String id, {bool copySuffix = true}) async {
    final src = await loadView(id);
    if (src == null) throw StateError('Документ не найден.');
    final draft = draftFromView(src);
    final copy = await createDocument(DocumentDraft(
      workspaceId: draft.workspaceId,
      docType: draft.docType,
      title: copySuffix ? '${draft.title} (копия)' : draft.title,
      docNumber: draft.docNumber,
      externalNumber: draft.externalNumber,
      issuer: draft.issuer,
      ownerName: draft.ownerName,
      category: draft.category,
      issueDate: draft.issueDate,
      dueDate: draft.dueDate,
      leadTimeDays: draft.leadTimeDays,
      isPerpetual: draft.isPerpetual,
      deadlineMode: draft.deadlineMode,
      workdaysCount: draft.workdaysCount,
      bufferDays: draft.bufferDays,
      recurrenceRule: draft.recurrenceRule,
      estimatedCost: draft.estimatedCost,
      currency: draft.currency,
      physicalLocation: draft.physicalLocation,
      custodyStatus: draft.custodyStatus,
      custodyHolder: draft.custodyHolder,
      custodyReturnDue: draft.custodyReturnDue,
      customFields: draft.customFields,
      notes: draft.notes,
      tags: draft.tags,
    ));
    await addLink(sourceDocId: copy.id, targetDocId: id, linkType: 'version');
    return copy;
  }

  /// Creates a new version of the document: copies requisites (fresh status)
  /// and connects it to the previous one as a replacement. Attachments are
  /// intentionally not copied.
  Future<DocumentView> createNewVersion(String id, {DateTime? newIssueDate, DateTime? newDueDate}) async {
    final src = await loadView(id);
    if (src == null) throw StateError('Документ не найден.');
    final draft = draftFromView(src);
    final created = await createDocument(DocumentDraft(
      workspaceId: draft.workspaceId,
      docType: draft.docType,
      title: draft.title,
      docNumber: draft.docNumber,
      externalNumber: draft.externalNumber,
      issuer: draft.issuer,
      ownerName: draft.ownerName,
      category: draft.category,
      issueDate: newIssueDate ?? draft.issueDate,
      dueDate: newDueDate ?? draft.dueDate,
      leadTimeDays: draft.leadTimeDays,
      isPerpetual: draft.isPerpetual,
      deadlineMode: draft.deadlineMode,
      workdaysCount: draft.workdaysCount,
      bufferDays: draft.bufferDays,
      recurrenceRule: draft.recurrenceRule,
      estimatedCost: draft.estimatedCost,
      currency: draft.currency,
      physicalLocation: draft.physicalLocation,
      custodyStatus: draft.custodyStatus,
      tags: draft.tags,
      notes: draft.notes,
    ));
    await patchDocument(created.id, DocumentsCompanion(parentVersionId: d.Value(id)));
    await addLink(sourceDocId: created.id, targetDocId: id, linkType: 'version');
    if (src.traffic.status != TrafficStatus.archived) {
      await archiveDocument(id);
    }
    return (await loadView(created.id))!;
  }

  DocumentDraft draftFromView(DocumentView v) => DocumentDraft(
        workspaceId: v.doc.workspaceId,
        docType: v.doc.docType,
        title: v.doc.title,
        docNumber: v.doc.docNumber ?? '',
        externalNumber: v.doc.externalNumber ?? '',
        issuer: v.doc.issuer ?? '',
        ownerName: v.doc.ownerName ?? '',
        category: v.doc.category ?? '',
        issueDate: msToDate(v.doc.issueDate),
        dueDate: msToDate(v.doc.dueDate),
        leadTimeDays: v.doc.leadTimeDays,
        isPerpetual: v.doc.isPerpetual == 1,
        deadlineMode: v.doc.deadlineMode,
        workdaysCount: v.doc.workdaysCount,
        bufferDays: decodeBufferDays(v.doc.bufferDaysJson),
        statusOverride: v.doc.statusOverride,
        recurrenceRule: v.doc.recurrenceRule,
        estimatedCost: v.doc.estimatedCost,
        currency: v.doc.currency,
        physicalLocation: v.doc.physicalLocation ?? '',
        custodyStatus: v.doc.custodyStatus,
        custodyHolder: v.doc.custodyHolder ?? '',
        custodyGivenAt: msToDate(v.doc.custodyGivenAt),
        custodyReturnDue: msToDate(v.doc.custodyReturnDue),
        customFields: _decodeMap(v.doc.customFieldsJson),
        notes: v.doc.notes ?? '',
        tags: v.tags.map((t) => t.name).toList(),
      );

  static String? _emptyToNull(String? v) {
    final t = (v ?? '').trim();
    return t.isEmpty ? null : t;
  }

  static Map<String, dynamic> _decodeMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return {};
    }
  }

  // ---------------------------------------------------------------------------
  // Tags
  // ---------------------------------------------------------------------------

  Future<List<Tag>> allTags() async {
    final tags = await db.select(db.tags).get();
    return tags.where((t) => t.isDeleted == 0).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<Tag> ensureTag(String rawName) async {
    final name = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) throw ArgumentError('Пустое имя тега');
    final all = await db.select(db.tags).get();
    final existing = all.where((t) => t.name.toLowerCase() == name.toLowerCase()).toList();
    if (existing.isNotEmpty) {
      final tag = existing.first;
      if (tag.isDeleted == 1) {
        final hlc = _todayClock;
        await (db.update(db.tags)..where((t) => t.id.equals(tag.id))).write(TagsCompanion(isDeleted: const d.Value(0), hlcUpdatedAt: d.Value(hlc)));
        await _logChange('tag', tag.id, table: 'tags', pk: ['id'], pkValues: [tag.id]);
        return (await (db.select(db.tags)..where((t) => t.id.equals(tag.id))).getSingle());
      }
      return tag;
    }
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db.into(db.tags).insert(TagsCompanion.insert(id: id, name: name, hlcUpdatedAt: hlc, originDeviceId: deviceId));
    await _logChange('tag', id, table: 'tags', pk: ['id'], pkValues: [id]);
    return (await (db.select(db.tags)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> setDocumentTags(String docId, Iterable<String> rawNames, {bool silent = false}) async {
    final names = rawNames.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    final tags = <Tag>[];
    for (final n in names) {
      tags.add(await ensureTag(n));
    }
    final wantedIds = tags.map((e) => e.id).toSet();
    final current = await (db.select(db.documentTags)..where((t) => t.documentId.equals(docId))).get();
    final currentIds = current.map((e) => e.tagId).toSet();
    for (final id in wantedIds.difference(currentIds)) {
      final hlc = _todayClock;
      await db.into(db.documentTags).insert(
            DocumentTagsCompanion.insert(documentId: docId, tagId: id, hlcUpdatedAt: hlc),
            mode: d.InsertMode.insertOrReplace,
          );
      await _logChange('document_tag', '$docId|$id', table: 'document_tags', pk: ['document_id', 'tag_id'], pkValues: [docId, id]);
    }
    for (final ct in current) {
      final shouldBeActive = wantedIds.contains(ct.tagId);
      if (shouldBeActive && ct.isDeleted != 0) {
        final hlc = _todayClock;
        await (db.update(db.documentTags)..where((t) => t.documentId.equals(docId) & t.tagId.equals(ct.tagId))).write(DocumentTagsCompanion(isDeleted: const d.Value(0), hlcUpdatedAt: d.Value(hlc)));
        await _logChange('document_tag', '$docId|${ct.tagId}', table: 'document_tags', pk: ['document_id', 'tag_id'], pkValues: [docId, ct.tagId]);
      } else if (!shouldBeActive && ct.isDeleted == 0) {
        final hlc = _todayClock;
        await (db.update(db.documentTags)..where((t) => t.documentId.equals(docId) & t.tagId.equals(ct.tagId))).write(DocumentTagsCompanion(isDeleted: const d.Value(1), hlcUpdatedAt: d.Value(hlc)));
        await _logChange('document_tag', '$docId|${ct.tagId}', table: 'document_tags', pk: ['document_id', 'tag_id'], pkValues: [docId, ct.tagId], operation: 'delete');
      }
    }
    await _reindex(docId);
    if (!silent) _changed();
  }

  // ---------------------------------------------------------------------------
  // Links
  // ---------------------------------------------------------------------------

  static const linkTypeLabels = <String, String>{
    'version': 'Предыдущая версия',
    'replacement': 'Заменяет документ',
    'addendum': 'Дополнение / приложение',
    'response': 'Ответ на письмо',
    'related': 'Связанный документ',
    'basis': 'Основание',
  };

  Future<DocumentLink> addLink({required String sourceDocId, required String targetDocId, required String linkType}) async {
    if (sourceDocId == targetDocId) throw StateError('Нельзя связать документ сам с собой.');
    final existing = await (db.select(db.documentLinks)..where((t) => t.sourceDocId.equals(sourceDocId) & t.targetDocId.equals(targetDocId))).get();
    if (existing.isNotEmpty) {
      if (existing.first.isDeleted == 1) {
        final hlc = _todayClock;
        await (db.update(db.documentLinks)..where((t) => t.id.equals(existing.first.id))).write(DocumentLinksCompanion(isDeleted: const d.Value(0), linkType: d.Value(linkType), hlcUpdatedAt: d.Value(hlc)));
        await _logChange('link', existing.first.id, table: 'document_links', pk: ['id'], pkValues: [existing.first.id]);
        _changed();
      }
      return (await (db.select(db.documentLinks)..where((t) => t.id.equals(existing.first.id))).getSingle());
    }
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db.into(db.documentLinks).insert(DocumentLinksCompanion.insert(
          id: id,
          sourceDocId: sourceDocId,
          targetDocId: targetDocId,
          linkType: linkType,
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          createdAt: _nowMs,
        ));
    await _logChange('link', id, table: 'document_links', pk: ['id'], pkValues: [id]);
    await _audit(sourceDocId, 'linked', payload: {'target_doc_id': targetDocId, 'link_type': linkType});
    _changed();
    return (await (db.select(db.documentLinks)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> removeLink(String linkId) async {
    final hlc = _todayClock;
    await (db.update(db.documentLinks)..where((t) => t.id.equals(linkId))).write(DocumentLinksCompanion(isDeleted: const d.Value(1), hlcUpdatedAt: d.Value(hlc)));
    await _logChange('link', linkId, table: 'document_links', pk: ['id'], pkValues: [linkId], operation: 'delete');
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Action items (prescriptions / checklists)
  // ---------------------------------------------------------------------------

  Future<ActionItem> addActionItem(
    String docId, {
    String? itemNumber,
    required String description,
    String? assignee,
    required DateTime dueDate,
    String? notes,
  }) async {
    final existing = await (db.select(db.actionItems)..where((t) => t.documentId.equals(docId))).get();
    final id = _uuid.v4();
    final hlc = _todayClock;
    final dueMs = dateToMs(dueDate);
    await db.into(db.actionItems).insert(ActionItemsCompanion.insert(
          id: id,
          documentId: docId,
          itemNumber: d.Value(_emptyToNull(itemNumber) ?? '${existing.where((a) => a.isDeleted == 0).length + 1}'),
          description: description.trim(),
          assignee: d.Value(_emptyToNull(assignee)),
          originalDueDate: d.Value(dueMs),
          dueDate: dueMs,
          notes: d.Value(_emptyToNull(notes)),
          sortOrder: d.Value(existing.length),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          updatedAt: _nowMs,
        ));
    await _logChange('action_item', id, table: 'action_items', pk: ['id'], pkValues: [id]);
    await _audit(docId, 'item_added', actionItemId: id, payload: {'description': description, 'due': formatIsoDate(dueDate)});
    await _logDocument(docId);
    _changed();
    return (await (db.select(db.actionItems)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateActionItem(
    String id, {
    String? itemNumber,
    String? description,
    String? assignee,
    DateTime? dueDate,
    String? notes,
  }) async {
    final item = await (db.select(db.actionItems)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(ActionItemsCompanion(
          itemNumber: itemNumber == null ? const d.Value.absent() : d.Value(_emptyToNull(itemNumber)),
          description: description == null ? const d.Value.absent() : d.Value(description.trim()),
          assignee: assignee == null ? const d.Value.absent() : d.Value(_emptyToNull(assignee)),
          dueDate: dueDate == null ? const d.Value.absent() : d.Value(dateToMs(dueDate)),
          originalDueDate: dueDate == null ? const d.Value.absent() : d.Value(item.originalDueDate ?? dateToMs(dueDate)),
          notes: notes == null ? const d.Value.absent() : d.Value(_emptyToNull(notes)),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('action_item', id, table: 'action_items', pk: ['id'], pkValues: [id]);
    await _logDocument(item.documentId);
    _changed();
  }

  Future<void> setActionItemStatus(String id, String status) async {
    final item = await (db.select(db.actionItems)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(ActionItemsCompanion(
          status: d.Value(status),
          completedAt: d.Value(status == 'done' ? _nowMs : null),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('action_item', id, table: 'action_items', pk: ['id'], pkValues: [id]);
    await _audit(item.documentId, status == 'done' ? 'item_done' : 'item_reopened', actionItemId: id);
    await _logDocument(item.documentId);
    _changed();
  }

  Future<void> deleteActionItem(String id) async {
    final item = await (db.select(db.actionItems)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(ActionItemsCompanion(
          isDeleted: const d.Value(1),
          deletedAt: d.Value(_nowMs),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await (db.update(db.attachments)..where((t) => t.actionItemId.equals(id))).write(const AttachmentsCompanion(actionItemId: d.Value(null)));
    await _logChange('action_item', id, table: 'action_items', pk: ['id'], pkValues: [id], operation: 'delete');
    await _logDocument(item.documentId);
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Attachments
  // ---------------------------------------------------------------------------

  static Future<String> hashFile(File file) => Isolate.run(() => sha256File(file));

  Future<AttachmentAddResult> addAttachmentFile(
    String docId,
    File source, {
    String? filename,
    String? mimeType,
    String role = 'primary',
    String? actionItemId,
    int pageCount = 1,
  }) async {
    final name = (filename ?? source.uri.pathSegments.last).trim();
    final sha = await hashFile(source);
    final existing = await (db.select(db.attachments)..where((t) => t.sha256Hash.equals(sha) & t.isDeleted.equals(0))).get();
    if (existing.isNotEmpty) {
      final dup = existing.first;
      return AttachmentAddResult(
        duplicateAttachment: dup,
        duplicateView: await loadView(dup.documentId),
      );
    }
    final stored = await blobs.encryptFile(source, dek);
    final id = _uuid.v4();
    final hlc = _todayClock;
    final list = await (db.select(db.attachments)..where((t) => t.documentId.equals(docId))).get();
    final all = await (db.select(db.attachments)..where((t) => t.sha256Hash.equals(sha))).get();
    // A previously deleted attachment may have kept its blob; reuse it if present.
    final reusable = all.where((a) => a.isDeleted == 1 && blobs.exists(a.blobUuid)).toList();
    var blobUuid = stored.blobUuid;
    var nonce = stored.nonceB64;
    var size = stored.sizeBytes;
    if (reusable.isNotEmpty) {
      blobUuid = reusable.first.blobUuid;
      nonce = reusable.first.nonceB64;
      size = reusable.first.sizeBytes;
      await blobs.deleteBlob(stored.blobUuid);
    }
    await db.into(db.attachments).insert(AttachmentsCompanion.insert(
          id: id,
          documentId: docId,
          actionItemId: d.Value(actionItemId),
          role: d.Value(role),
          originalFilename: name.isEmpty ? 'file.bin' : name,
          mimeType: mimeType ?? guessMimeType(name),
          sizeBytes: size,
          pageCount: d.Value(pageCount),
          blobUuid: blobUuid,
          nonceB64: nonce,
          sha256Hash: sha,
          sortOrder: d.Value(list.where((a) => a.isDeleted == 0).length),
          ocrStatus: d.Value('pending'),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          createdAt: _nowMs,
        ));
    await _logChange('attachment', id, table: 'attachments', pk: ['id'], pkValues: [id]);
    await _audit(docId, 'attachment_added', actionItemId: actionItemId, payload: {'filename': name, 'size': size, 'role': role});
    await _reindex(docId);
    _changed();
    final att = await (db.select(db.attachments)..where((t) => t.id.equals(id))).getSingle();
    return AttachmentAddResult(attachment: att);
  }

  Future<AttachmentAddResult> addAttachmentBytes(
    String docId,
    Uint8List bytes, {
    required String filename,
    String? mimeType,
    String role = 'primary',
    String? actionItemId,
    int pageCount = 1,
  }) async {
    blobs.tempDir.createSync(recursive: true);
    final tmp = File('${blobs.tempDir.path}${Platform.pathSeparator}upload_${_uuid.v4()}_${filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      return await addAttachmentFile(docId, tmp, filename: filename, mimeType: mimeType, role: role, actionItemId: actionItemId, pageCount: pageCount);
    } finally {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> addExistingAttachmentToDocument(String docId, String existingAttachmentId, {String role = 'primary', String? actionItemId}) async {
    final src = await (db.select(db.attachments)..where((t) => t.id.equals(existingAttachmentId))).getSingleOrNull();
    if (src == null) return;
    if (src.documentId == docId) return;
    final id = _uuid.v4();
    final hlc = _todayClock;
    final list = await (db.select(db.attachments)..where((t) => t.documentId.equals(docId))).get();
    await db.into(db.attachments).insert(AttachmentsCompanion.insert(
          id: id,
          documentId: docId,
          actionItemId: d.Value(actionItemId),
          role: d.Value(role),
          originalFilename: src.originalFilename,
          mimeType: src.mimeType,
          sizeBytes: src.sizeBytes,
          pageCount: d.Value(src.pageCount),
          blobUuid: src.blobUuid,
          nonceB64: src.nonceB64,
          sha256Hash: src.sha256Hash,
          localState: d.Value(src.localState),
          sortOrder: d.Value(list.where((a) => a.isDeleted == 0).length),
          ocrStatus: d.Value('pending'),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          createdAt: _nowMs,
        ));
    await _logChange('attachment', id, table: 'attachments', pk: ['id'], pkValues: [id]);
    await _audit(docId, 'attachment_added', payload: {'filename': src.originalFilename, 'shared_from': src.documentId});
    await _reindex(docId);
    _changed();
  }

  Future<void> updateAttachmentOcr(
    String attachmentId, {
    required String ocrText,
    int? qualityScore,
    String? status,
    int? pageCount,
  }) async {
    final att = await (db.select(db.attachments)..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (att == null) return;
    final gz = Uint8List.fromList(gzip.encode(utf8.encode(ocrText)));
    final hlc = _todayClock;
    await (db.update(db.attachments)..where((t) => t.id.equals(attachmentId))).write(AttachmentsCompanion(
          ocrTextGz: d.Value(gz),
          ocrQualityScore: d.Value(qualityScore),
          ocrStatus: d.Value(status ?? 'done'),
          pageCount: pageCount == null ? const d.Value.absent() : d.Value(pageCount),
          hlcUpdatedAt: d.Value(hlc),
        ));
    await _logChange('attachment', attachmentId, table: 'attachments', pk: ['id'], pkValues: [attachmentId]);
    await _reindex(att.documentId);
    _changed();
  }

  Future<void> removeAttachment(String attachmentId) async {
    final att = await (db.select(db.attachments)..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (att == null) return;
    final hlc = _todayClock;
    await (db.update(db.attachments)..where((t) => t.id.equals(attachmentId))).write(AttachmentsCompanion(
          isDeleted: const d.Value(1),
          deletedAt: d.Value(_nowMs),
          hlcUpdatedAt: d.Value(hlc),
        ));
    await _deleteBlobIfUnreferenced(att.blobUuid, excludingAttachmentId: attachmentId);
    await _logChange('attachment', attachmentId, table: 'attachments', pk: ['id'], pkValues: [attachmentId], operation: 'delete');
    await _audit(att.documentId, 'attachment_removed', payload: {'filename': att.originalFilename});
    await _reindex(att.documentId);
    _changed();
  }

  Future<void> setAttachmentRole(String attachmentId, String role, {String? actionItemId, bool clearActionItem = false}) async {
    final att = await (db.select(db.attachments)..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (att == null) return;
    final hlc = _todayClock;
    await (db.update(db.attachments)..where((t) => t.id.equals(attachmentId))).write(AttachmentsCompanion(
          role: d.Value(role),
          actionItemId: clearActionItem ? const d.Value(null) : (actionItemId == null ? const d.Value.absent() : d.Value(actionItemId)),
          hlcUpdatedAt: d.Value(hlc),
        ));
    await _logChange('attachment', attachmentId, table: 'attachments', pk: ['id'], pkValues: [attachmentId]);
    _changed();
  }

  Future<void> _deleteBlobIfUnreferenced(String blobUuid, {String? excludingAttachmentId}) async {
    final refs = await (db.select(db.attachments)..where((t) => t.blobUuid.equals(blobUuid) & t.isDeleted.equals(0))).get();
    final active = refs.where((a) => a.id != excludingAttachmentId).toList();
    if (active.isEmpty) await blobs.deleteBlob(blobUuid);
  }

  Future<String?> readOcrText(Attachment att) async {
    final gz = att.ocrTextGz;
    if (gz == null || gz.isEmpty) return null;
    try {
      return utf8.decode(gzip.decode(gz), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Audit
  // ---------------------------------------------------------------------------

  Future<List<AuditEntry>> auditFor(String documentId) async {
    final rows = await (db.select(db.auditEntries)..where((t) => t.documentId.equals(documentId))).get();
    return rows..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  static String auditLabel(String eventType) => switch (eventType) {
        'created' => 'Карточка создана',
        'received' => 'Документ получен (входящий)',
        'updated' => 'Карточка изменена',
        'deleted' => 'Перемещено в корзину',
        'restored' => 'Восстановлено из корзины',
        'status_changed' => 'Изменён статус',
        'due_date_changed' => 'Изменён срок',
        'attachment_added' => 'Добавлено вложение',
        'attachment_removed' => 'Удалено вложение',
        'ocr_done' => 'Выполнено распознавание',
        'item_added' => 'Добавлен пункт предписания',
        'item_done' => 'Пункт исполнен',
        'item_reopened' => 'Пункт возвращён в работу',
        'linked' => 'Добавлена связь',
        'inbox_processed' => 'Разобран входящий',
        'submitted' => 'Оригинал передан',
        'returned' => 'Оригинал возвращён',
        'exported' => 'Сформирован экспорт',
        _ => eventType,
      };

  // ---------------------------------------------------------------------------
  // Dossiers
  // ---------------------------------------------------------------------------

  Future<List<Dossier>> allDossiers() async {
    final list = await (db.select(db.dossiers)..orderBy([(t) => d.OrderingTerm.desc(t.isPinned)])).get();
    return list.where((e) => e.isDeleted == 0).toList();
  }

  Future<Dossier> createDossier({required String name, String? description, String? ownerFilter, String? workspaceId, String? templateId}) async {
    final ws = workspaceId ?? await defaultWorkspaceId();
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db.into(db.dossiers).insert(DossiersCompanion.insert(
          id: id,
          workspaceId: ws,
          name: name.trim(),
          description: d.Value(_emptyToNull(description)),
          ownerFilter: d.Value(_emptyToNull(ownerFilter)),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          updatedAt: _nowMs,
        ));
    await _logChange('dossier', id, table: 'dossiers', pk: ['id'], pkValues: [id]);
    if (templateId != null) {
      final tpl = dossierTemplates.where((t) => t.id == templateId);
      if (tpl.isNotEmpty) {
        var order = 0;
        for (final item in tpl.first.items) {
          await addRequirement(id, item.title, ruleJson: item.rule, mandatory: item.mandatory, sortOrder: order++);
        }
      }
    }
    _changed();
    return (await (db.select(db.dossiers)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateDossier(String id, {String? name, String? description, String? ownerFilter, bool? isPinned}) async {
    final hlc = _todayClock;
    await (db.update(db.dossiers)..where((t) => t.id.equals(id))).write(DossiersCompanion(
          name: name == null ? const d.Value.absent() : d.Value(name.trim()),
          description: description == null ? const d.Value.absent() : d.Value(_emptyToNull(description)),
          ownerFilter: ownerFilter == null ? const d.Value.absent() : d.Value(_emptyToNull(ownerFilter)),
          isPinned: isPinned == null ? const d.Value.absent() : d.Value(isPinned ? 1 : 0),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('dossier', id, table: 'dossiers', pk: ['id'], pkValues: [id]);
    _changed();
  }

  Future<void> deleteDossier(String id) async {
    final hlc = _todayClock;
    await (db.update(db.dossiers)..where((t) => t.id.equals(id))).write(DossiersCompanion(
          isDeleted: const d.Value(1),
          deletedAt: d.Value(_nowMs),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('dossier', id, table: 'dossiers', pk: ['id'], pkValues: [id], operation: 'delete');
    _changed();
  }

  Future<List<DossierRequirement>> requirementsFor(String dossierId) async {
    final list = await (db.select(db.dossierRequirements)..where((t) => t.dossierId.equals(dossierId))).get();
    return list.where((r) => r.isDeleted == 0).toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  Future<DossierRequirement> addRequirement(
    String dossierId,
    String title, {
    String? ruleJson,
    bool mandatory = true,
    int? sortOrder,
  }) async {
    final existing = await (db.select(db.dossierRequirements)..where((t) => t.dossierId.equals(dossierId))).get();
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db.into(db.dossierRequirements).insert(DossierRequirementsCompanion.insert(
          id: id,
          dossierId: dossierId,
          title: title.trim().isEmpty ? 'Требование' : title.trim(),
          autoMatchRuleJson: d.Value(_emptyToNull(ruleJson)),
          isMandatory: d.Value(mandatory ? 1 : 0),
          sortOrder: d.Value(sortOrder ?? existing.length),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          updatedAt: _nowMs,
        ));
    await _logChange('dossier_req', id, table: 'dossier_requirements', pk: ['id'], pkValues: [id]);
    _changed();
    return (await (db.select(db.dossierRequirements)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateRequirement(
    String id, {
    String? title,
    String? linkedDocumentId,
    bool clearLink = false,
    String? ruleJson,
    bool clearRule = false,
    bool? mandatory,
  }) async {
    final hlc = _todayClock;
    await (db.update(db.dossierRequirements)..where((t) => t.id.equals(id))).write(DossierRequirementsCompanion(
          title: title == null ? const d.Value.absent() : d.Value(title.trim()),
          linkedDocumentId: clearLink ? const d.Value(null) : (linkedDocumentId == null ? const d.Value.absent() : d.Value(_emptyToNull(linkedDocumentId))),
          autoMatchRuleJson: clearRule ? const d.Value(null) : (ruleJson == null ? const d.Value.absent() : d.Value(_emptyToNull(ruleJson))),
          isMandatory: mandatory == null ? const d.Value.absent() : d.Value(mandatory ? 1 : 0),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('dossier_req', id, table: 'dossier_requirements', pk: ['id'], pkValues: [id]);
    _changed();
  }

  Future<void> deleteRequirement(String id) async {
    final hlc = _todayClock;
    await (db.update(db.dossierRequirements)..where((t) => t.id.equals(id))).write(DossierRequirementsCompanion(
          isDeleted: const d.Value(1),
          hlcUpdatedAt: d.Value(hlc),
          updatedAt: d.Value(_nowMs),
        ));
    await _logChange('dossier_req', id, table: 'dossier_requirements', pk: ['id'], pkValues: [id], operation: 'delete');
    _changed();
  }

  bool matchesRule(DocumentView v, AutoMatchRule rule) {
    final haystack = [
      v.title,
      v.doc.docNumber ?? '',
      v.doc.issuer ?? '',
      v.doc.ownerName ?? '',
      v.doc.category ?? '',
      v.doc.notes ?? '',
      v.tagsLine,
    ].join(' ').toLowerCase().replaceAll('ё', 'е');
    if ((rule.category ?? '').isNotEmpty && (v.doc.category ?? '').trim().toLowerCase() != rule.category!.trim().toLowerCase()) return false;
    if ((rule.docType ?? '').isNotEmpty && v.doc.docType != rule.docType) return false;
    if ((rule.tag ?? '').isNotEmpty && !v.tags.any((t) => t.name.toLowerCase() == rule.tag!.toLowerCase())) return false;
    if ((rule.titleContains ?? '').isNotEmpty && !v.title.toLowerCase().replaceAll('ё', 'е').contains(rule.titleContains!.toLowerCase().replaceAll('ё', 'е'))) return false;
    if ((rule.keyword ?? '').isNotEmpty && !haystack.contains(rule.keyword!.toLowerCase().replaceAll('ё', 'е'))) return false;
    return true;
  }

  Future<DossierMatrix> computeDossierMatrix(String dossierId, {List<DocumentView>? allViews}) async {
    final dossier = await (db.select(db.dossiers)..where((t) => t.id.equals(dossierId))).getSingle();
    final reqs = await requirementsFor(dossierId);
    final views = allViews ?? await loadAllViews();
    final byId = {for (final v in views) v.id: v};
    final owner = (dossier.ownerFilter ?? '').trim().toLowerCase();
    final scoped = owner.isEmpty
        ? views
        : views.where((v) => (v.doc.ownerName ?? '').toLowerCase().contains(owner)).toList();
    final candidates = scoped.where((v) => v.traffic.status != TrafficStatus.archived && v.traffic.status != TrafficStatus.done).toList();

    bool isExpired(DocumentView v) => v.traffic.status == TrafficStatus.overdue;

    final rows = <DossierRequirementStatus>[];
    for (final req in reqs) {
      if ((req.linkedDocumentId ?? '').isNotEmpty && byId.containsKey(req.linkedDocumentId)) {
        final v = byId[req.linkedDocumentId]!;
        rows.add(DossierRequirementStatus(requirement: req, document: v, matchedBy: 'Связан вручную', isExpired: isExpired(v)));
        continue;
      }
      final rule = AutoMatchRule.tryParse(req.autoMatchRuleJson);
      if (rule == null) {
        rows.add(DossierRequirementStatus(requirement: req));
        continue;
      }
      final matched = candidates.where((v) => matchesRule(v, rule)).toList()
        ..sort((a, b) {
          final ae = isExpired(a) ? 1 : 0;
          final be = isExpired(b) ? 1 : 0;
          if (ae != be) return ae.compareTo(be);
          final ad = a.doc.issueDate ?? 0;
          final bd = b.doc.issueDate ?? 0;
          if (ad != bd) return bd.compareTo(ad);
          return a.daysLeft.compareTo(b.daysLeft);
        });
      if (matched.isEmpty) {
        rows.add(DossierRequirementStatus(requirement: req));
      } else {
        final best = matched.first;
        rows.add(DossierRequirementStatus(requirement: req, document: best, matchedBy: 'Автоподбор: ${rule.labelRu}', isExpired: isExpired(best)));
      }
    }
    return DossierMatrix(dossier: dossier, rows: rows, candidateDocuments: candidates);
  }

  // ---------------------------------------------------------------------------
  // Saved presets
  // ---------------------------------------------------------------------------

  Future<List<SavedPreset>> savedPresets([String? presetType]) async {
    final list = await db.select(db.savedPresets).get();
    return list.where((p) => p.isDeleted == 0 && (presetType == null || p.presetType == presetType)).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<SavedPreset> savePreset(String presetType, String name, Map<String, dynamic> config) async {
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db.into(db.savedPresets).insert(SavedPresetsCompanion.insert(
          id: id,
          presetType: presetType,
          name: name.trim(),
          configJson: jsonEncode(config),
          hlcUpdatedAt: hlc,
          originDeviceId: deviceId,
          updatedAt: _nowMs,
        ));
    await _logChange('preset', id, table: 'saved_presets', pk: ['id'], pkValues: [id]);
    _changed();
    return (await (db.select(db.savedPresets)..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> deletePreset(String id) async {
    final hlc = _todayClock;
    await (db.update(db.savedPresets)..where((t) => t.id.equals(id))).write(SavedPresetsCompanion(isDeleted: const d.Value(1), hlcUpdatedAt: d.Value(hlc), updatedAt: d.Value(_nowMs)));
    await _logChange('preset', id, table: 'saved_presets', pk: ['id'], pkValues: [id], operation: 'delete');
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Filtering, sorting, search
  // ---------------------------------------------------------------------------

  static String guessMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic')) return 'image/heic';
    if (lower.endsWith('.xlsx')) return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.txt')) return 'text/plain';
    return 'application/octet-stream';
  }

  String searchableText(DocumentView v) {
    final b = StringBuffer()
      ..write(v.title)
      ..write(' ')
      ..write(v.doc.docNumber ?? '')
      ..write(' ')
      ..write(v.doc.externalNumber ?? '')
      ..write(' ')
      ..write(v.doc.issuer ?? '')
      ..write(' ')
      ..write(v.doc.ownerName ?? '')
      ..write(' ')
      ..write(v.doc.category ?? '')
      ..write(' ')
      ..write(v.doc.physicalLocation ?? '')
      ..write(' ')
      ..write(v.doc.notes ?? '')
      ..write(' ')
      ..write(v.tagsLine);
    for (final att in v.attachments) {
      final gz = att.ocrTextGz;
      if (gz != null && gz.isNotEmpty) {
        try {
          b.write(' ');
          b.write(utf8.decode(gzip.decode(gz), allowMalformed: true));
        } catch (_) {}
      }
      b.write(' ');
      b.write(att.originalFilename);
    }
    return b.toString().toLowerCase().replaceAll('ё', 'е');
  }

  Future<List<DocumentView>> filterViews(List<DocumentView> views, DocumentFilter filter) async {
    final tokens = filter.query.trim().toLowerCase().replaceAll('ё', 'е').split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    Set<String>? ftsIds;
    if (tokens.isNotEmpty) {
      try {
        ftsIds = (await db.ftsSearch(filter.query.trim())).toSet();
      } catch (_) {
        ftsIds = const {};
      }
    }
    final result = <DocumentView>[];
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      final s = v.status;
      if (!filter.includeArchived && s == TrafficStatus.archived) continue;
      if (!filter.includeDone && s == TrafficStatus.done) continue;
      if (filter.statuses.isNotEmpty && !filter.statuses.contains(s)) continue;
      if (filter.category != null && (v.doc.category ?? '') != filter.category) continue;
      if (filter.docType != null && v.doc.docType != filter.docType) continue;
      if (filter.workspaceId != null && v.doc.workspaceId != filter.workspaceId) continue;
      if (filter.owner != null && (v.doc.ownerName ?? '') != filter.owner) continue;
      if (filter.tagId != null && !v.tags.any((t) => t.id == filter.tagId)) continue;
      if (filter.onlyInbox && v.doc.isInbox != 1) continue;
      if (filter.onlyWithDeadline && v.effectiveDueDate == null) continue;
      if (tokens.isNotEmpty) {
        if (ftsIds != null && ftsIds.contains(v.id)) continue; // already matched
        final hay = searchableText(v);
        if (!tokens.every(hay.contains)) continue;
      }
      result.add(v);
    }
    _sortViews(result, filter.sort);
    return result;
  }

  void _sortViews(List<DocumentView> views, String sort) {
    int rank(TrafficStatus s) => switch (s) {
          TrafficStatus.overdue => 0,
          TrafficStatus.critical => 1,
          TrafficStatus.warning => 2,
          TrafficStatus.inProgress => 3,
          TrafficStatus.ok => 4,
          TrafficStatus.done => 5,
          TrafficStatus.archived => 6,
        };
    views.sort((a, b) {
      switch (sort) {
        case 'due':
          final ad = a.effectiveDueDate;
          final bd = b.effectiveDueDate;
          if (ad == null && bd == null) return a.title.compareTo(b.title);
          if (ad == null) return 1;
          if (bd == null) return -1;
          final c = ad.compareTo(bd);
          return c != 0 ? c : a.title.compareTo(b.title);
        case 'title':
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case 'created':
          return b.doc.createdAt.compareTo(a.doc.createdAt);
        case 'cost':
          return (b.doc.estimatedCost ?? 0).compareTo(a.doc.estimatedCost ?? 0);
        case 'urgency':
        default:
          final ar = rank(a.status);
          final br = rank(b.status);
          if (ar != br) return ar.compareTo(br);
          final ad = a.effectiveDueDate;
          final bd = b.effectiveDueDate;
          if (ad != null && bd != null) {
            final c = ad.compareTo(bd);
            if (c != 0) return c;
          } else if (ad != null) {
            return -1;
          } else if (bd != null) {
            return 1;
          }
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Statistics
  // ---------------------------------------------------------------------------

  Map<TrafficStatus, int> statusCounts(List<DocumentView> views) {
    final counts = <TrafficStatus, int>{};
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      counts[v.status] = (counts[v.status] ?? 0) + 1;
    }
    return counts;
  }

  double totalBudget(List<DocumentView> views, {bool activeOnly = true}) => views
      .where((v) => v.doc.isDeleted == 0 && (!activeOnly || (v.status != TrafficStatus.archived && v.status != TrafficStatus.done && v.status != TrafficStatus.ok)))
      .fold<double>(0, (s, v) => s + (v.doc.estimatedCost ?? 0));
}
