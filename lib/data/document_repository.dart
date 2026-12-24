import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart' as d;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/archive/thumbnail_generator.dart';
import '../core/calendar/recurrence_rule.dart';
import '../core/calendar/traffic_light_evaluator.dart';
import '../core/calendar/workday_calculator.dart';
import '../core/crypto/blob_store.dart';
import '../core/crypto/crypto_service.dart';
import '../core/database/app_database.dart';
import '../core/sync/hlc_clock.dart';
import '../core/utils/dr_date.dart';
import '../core/utils/safe_log.dart';
import '../services/pdf_render_service.dart';
import 'duplicate_models.dart';
import 'models.dart';

class AttachmentAddResult {
  const AttachmentAddResult({
    this.attachment,
    this.duplicateAttachment,
    this.duplicateView,
  });
  final Attachment? attachment;
  final Attachment? duplicateAttachment;
  final DocumentView? duplicateView;
  bool get isDuplicate => duplicateAttachment != null;
}

class DossierTemplateDef {
  const DossierTemplateDef({
    required this.id,
    required this.name,
    required this.description,
    required this.items,
  });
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
  }) : _now = now ?? DateTime.now,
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
      description:
          'Документы водителя и автомобиля для проверки ГИБДД и выезда.',
      items: [
        DossierTemplateItem(
          'Водительское удостоверение',
          rule: '{"keyword":"водительск"}',
        ),
        DossierTemplateItem('Полис ОСАГО / КАСКО', rule: '{"keyword":"осаго"}'),
        DossierTemplateItem(
          'Медицинская справка',
          rule: '{"keyword":"медицинск"}',
        ),
        DossierTemplateItem(
          'Договор / доверенность',
          rule: '{"keyword":"доверенност"}',
        ),
        DossierTemplateItem(
          'Удостоверение / аттестация',
          rule: '{"keyword":"аттестац"}',
          mandatory: false,
        ),
      ],
    ),
    DossierTemplateDef(
      id: 'fire_safety',
      name: 'Пожарная безопасность',
      description: 'Комплект организации по пожарной безопасности.',
      items: [
        DossierTemplateItem(
          'Договор на обслуживание сигнализации',
          rule: '{"keyword":"пожарн"}',
        ),
        DossierTemplateItem('План эвакуации', rule: '{"keyword":"эвакуац"}'),
        DossierTemplateItem(
          'Приказ о противопожарном режиме',
          rule: '{"keyword":"противопожарн"}',
        ),
        DossierTemplateItem(
          'Обучение / удостоверение по ПБ',
          rule: '{"keyword":"пожарно-техническ"}',
        ),
        DossierTemplateItem(
          'Журнал учёта огнетушителей',
          rule: '{"keyword":"огнетушител"}',
          mandatory: false,
        ),
      ],
    ),
    DossierTemplateDef(
      id: 'labor_safety',
      name: 'Охрана труда',
      description: 'Документы по охране труда сотрудников.',
      items: [
        DossierTemplateItem(
          'Удостоверение по охране труда',
          rule: '{"keyword":"охране труда"}',
        ),
        DossierTemplateItem(
          'Протокол проверки знаний',
          rule: '{"keyword":"аттестац"}',
        ),
        DossierTemplateItem(
          'Медицинский осмотр',
          rule: '{"keyword":"медицинск"}',
        ),
        DossierTemplateItem(
          'СИЗ / средства защиты',
          rule: '{"keyword":"средства"}',
          mandatory: false,
        ),
        DossierTemplateItem(
          'Предписание по охране труда',
          rule: '{"doc_type":"prescription"}',
          mandatory: false,
        ),
      ],
    ),
    DossierTemplateDef(
      id: 'personal',
      name: 'Личные документы',
      description: 'Базовый комплект личных документов.',
      items: [
        DossierTemplateItem(
          'Паспорт гражданина РФ',
          rule: '{"keyword":"паспорт"}',
        ),
        DossierTemplateItem(
          'Заграничный паспорт',
          rule: '{"keyword":"заграничн"}',
        ),
        DossierTemplateItem(
          'СНИЛС / ИНН',
          rule: '{"keyword":"снилс"}',
          mandatory: false,
        ),
        DossierTemplateItem(
          'Полис ОМС',
          rule: '{"keyword":"полис омс"}',
          mandatory: false,
        ),
      ],
    ),
    DossierTemplateDef(
      id: 'contractor',
      name: 'Договорной пакет контрагента',
      description: 'Комплект документов для проверки контрагента.',
      items: [
        DossierTemplateItem('Договор', rule: '{"keyword":"договор"}'),
        DossierTemplateItem(
          'Доверенность',
          rule: '{"keyword":"доверенност"}',
          mandatory: false,
        ),
        DossierTemplateItem(
          'Лицензия / допуск',
          rule: '{"keyword":"лицензи"}',
          mandatory: false,
        ),
        DossierTemplateItem(
          'Акты и приложения',
          rule: '{"keyword":"акт"}',
          mandatory: false,
        ),
      ],
    ),
  ];

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  /// Tables whose rows carry `field_hlcs_json` and are merged at field level.
  static const _fieldLevelTables = {
    'workspaces',
    'documents',
    'action_items',
    'dossiers',
  };

  static bool _payloadEqual(Object? a, Object? b) {
    if (a == null && b == null) return true;
    if (a is num && b is num) return a == b;
    return a == b;
  }

  Future<void> _logChange(
    String entityType,
    String entityId, {
    required String table,
    required List<String> pk,
    required List<Object?> pkValues,
    String operation = 'upsert',
  }) async {
    try {
      final where = pk.map((k) => '$k = ?').join(' AND ');
      final vars = pkValues.map((v) => d.Variable(v)).toList();
      final rows = await db
          .customSelect(
            'SELECT * FROM $table WHERE $where LIMIT 1',
            variables: vars,
          )
          .get();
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
      final hlc = _todayClock;
      payload['hlc_updated_at'] = hlc;
      String? fieldHlcsJson;
      if (operation == 'upsert' && _fieldLevelTables.contains(table)) {
        // Per-field HLCs: compare the new row with the previously logged state
        // of this entity and bump the HLC only for fields that actually
        // changed. This is what makes concurrent edits to different fields on
        // two devices merge silently instead of producing conflicts.
        Map<String, dynamic>? prev;
        try {
          final prevRows = await db
              .customSelect(
                'SELECT payload_json FROM sync_changelog WHERE entity_id = ? AND entity_type = ? ORDER BY seq_id DESC LIMIT 1',
                variables: [d.Variable(entityId), d.Variable(entityType)],
              )
              .get();
          if (prevRows.isNotEmpty) {
            final decoded = jsonDecode(
              prevRows.first.data['payload_json'].toString(),
            );
            if (decoded is Map) prev = decoded.cast<String, dynamic>();
          }
        } catch (_) {}
        final fieldHlcs = <String, String>{};
        try {
          final raw = payload['field_hlcs_json'];
          if (raw is String && raw.isNotEmpty) {
            (jsonDecode(raw) as Map).forEach(
              (k, v) => fieldHlcs[k.toString()] = v.toString(),
            );
          }
        } catch (_) {}
        for (final key in payload.keys.toList()) {
          if (key == 'field_hlcs_json' ||
              key == 'hlc_updated_at' ||
              key == 'origin_device_id' ||
              key == 'updated_at')
            continue;
          if (prev == null ||
              !prev.containsKey(key) ||
              !_payloadEqual(prev[key], payload[key])) {
            fieldHlcs[key] = hlc;
          }
        }
        fieldHlcsJson = jsonEncode(fieldHlcs);
        payload['field_hlcs_json'] = fieldHlcsJson;
        await db.customStatement(
          'UPDATE $table SET field_hlcs_json = ?, hlc_updated_at = ? WHERE $where',
          [fieldHlcsJson, hlc, ...pkValues],
        );
      } else {
        // Keep the row's HLC identical to the changelog HLC so the merge engine
        // compares the same stamps on both sides.
        await db.customStatement(
          'UPDATE $table SET hlc_updated_at = ? WHERE $where',
          [hlc, ...pkValues],
        );
      }
      await db
          .into(db.syncChangelogs)
          .insert(
            SyncChangelogsCompanion.insert(
              hlcTs: hlc,
              entityType: entityType,
              entityId: entityId,
              operation: operation,
              payloadJson: jsonEncode(payload),
              originDeviceId: deviceId,
            ),
            mode: d.InsertMode.insertOrIgnore,
          );
    } catch (e) {
      SafeLog.warn(
        'Changelog append failed for $entityType: ${e.runtimeType}',
        name: 'repo',
      );
    }
  }

  /// Appends a changelog entry for a module table using the same HLC and
  /// field-level protocol as core repository methods.
  Future<void> logSyncChange(
    String entityType,
    String entityId, {
    required String table,
    required List<String> pk,
    required List<Object?> pkValues,
    String operation = 'upsert',
  }) => _logChange(
    entityType,
    entityId,
    table: table,
    pk: pk,
    pkValues: pkValues,
    operation: operation,
  );

  Future<void> _logDocument(String id, {String operation = 'upsert'}) =>
      _logChange(
        'document',
        id,
        table: 'documents',
        pk: ['id'],
        pkValues: [id],
        operation: operation,
      );

  Future<void> _audit(
    String documentId,
    String eventType, {
    String? actionItemId,
    Map<String, dynamic> payload = const {},
  }) async {
    final id = _uuid.v4();
    final ts = _nowMs;
    await db
        .into(db.auditEntries)
        .insert(
          AuditEntriesCompanion.insert(
            id: id,
            documentId: documentId,
            actionItemId: d.Value(actionItemId),
            eventType: eventType,
            payloadJson: d.Value(jsonEncode(payload)),
            hlcUpdatedAt: _todayClock,
            originDeviceId: deviceId,
            createdAt: ts,
          ),
        );
    // audit_log is synced append-only: every comment / event reaches the other
    // devices as a changelog entry (section 9.4).
    await _logChange(
      'audit',
      id,
      table: 'audit_log',
      pk: ['id'],
      pkValues: [id],
    );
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
    final all = await (db.select(
      db.workspaces,
    )..orderBy([(t) => d.OrderingTerm.asc(t.sortOrder)])).get();
    return includeDeleted ? all : all.where((w) => w.isDeleted == 0).toList();
  }

  Future<void> ensureDefaultWorkspaces() async {
    final existing = await workspaces();
    if (existing.isNotEmpty) return;
    await createWorkspace('Личное', icon: 'home', colorHex: '#0F766E');
    await createWorkspace('Работа', icon: 'work', colorHex: '#1D4ED8');
    await createWorkspace(
      'Семья',
      icon: 'family_restroom',
      colorHex: '#7C3AED',
    );
  }

  Future<Workspace> createWorkspace(
    String name, {
    String? icon,
    String? colorHex,
    bool isPrivate = false,
  }) async {
    final id = _uuid.v4();
    final ts = _nowMs;
    final all = await workspaces(includeDeleted: true);
    final hlc = _todayClock;
    await db
        .into(db.workspaces)
        .insert(
          WorkspacesCompanion.insert(
            id: id,
            name: name.trim(),
            icon: d.Value(icon),
            colorHex: d.Value(colorHex),
            isPrivate: d.Value(isPrivate ? 1 : 0),
            sortOrder: d.Value(all.length),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            updatedAt: ts,
          ),
        );
    await _logChange(
      'workspace',
      id,
      table: 'workspaces',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
    return (await (db.select(
      db.workspaces,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateWorkspace(
    String id, {
    String? name,
    String? icon,
    String? colorHex,
    bool? isPrivate,
  }) async {
    final hlc = _todayClock;
    await (db.update(db.workspaces)..where((t) => t.id.equals(id))).write(
      WorkspacesCompanion(
        name: name == null ? const d.Value.absent() : d.Value(name.trim()),
        icon: icon == null ? const d.Value.absent() : d.Value(icon),
        colorHex: colorHex == null ? const d.Value.absent() : d.Value(colorHex),
        isPrivate: isPrivate == null
            ? const d.Value.absent()
            : d.Value(isPrivate ? 1 : 0),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'workspace',
      id,
      table: 'workspaces',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
  }

  Future<void> softDeleteWorkspace(String id) async {
    final docsIn = await (db.select(
      db.documents,
    )..where((t) => t.workspaceId.equals(id) & t.isDeleted.equals(0))).get();
    if (docsIn.isNotEmpty) {
      throw StateError(
        'В папке ещё есть документы (${docsIn.length}). Перенесите их в другую папку.',
      );
    }
    final remaining = (await workspaces()).where((w) => w.id != id).toList();
    if (remaining.isEmpty)
      throw StateError('Нельзя удалить единственную папку.');
    final hlc = _todayClock;
    await (db.update(db.workspaces)..where((t) => t.id.equals(id))).write(
      WorkspacesCompanion(
        isDeleted: const d.Value(1),
        deletedAt: d.Value(_nowMs),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'workspace',
      id,
      table: 'workspaces',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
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
    if (due == null &&
        doc.docType == 'prescription' &&
        activeActions.isNotEmpty) {
      final open =
          activeActions
              .where((a) => a.status != 'done')
              .map((a) => a.dueDate)
              .toList()
            ..sort();
      if (open.isNotEmpty) due = msToDate(open.first);
    }
    final allDone =
        doc.docType == 'prescription' &&
        activeActions.isNotEmpty &&
        activeActions.every((a) => a.status == 'done');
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
  DateTime? computeDueDate(
    DateTime? issue, {
    required String mode,
    int? calendarDays,
    int? workdaysCount,
  }) {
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
    final list =
        all.where((a) => a.documentId == docId && a.isDeleted == 0).toList()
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
    final docActions =
        actions
            .where((a) => a.documentId == doc.id && a.isDeleted == 0)
            .toList()
          ..sort((a, b) {
            final c = a.sortOrder.compareTo(b.sortOrder);
            return c != 0 ? c : a.dueDate.compareTo(b.dueDate);
          });
    final tagById = {for (final t in tags) t.id: t};
    final docTags =
        (docTagIds[doc.id] ?? const <String>{})
            .map((id) => tagById[id])
            .whereType<Tag>()
            .where((t) => t.isDeleted == 0)
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    final fallbackWorkspace =
        workspace ??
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
      links: links
          .where(
            (l) =>
                l.isDeleted == 0 &&
                (l.sourceDocId == doc.id || l.targetDocId == doc.id),
          )
          .toList(),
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
      views.add(
        _buildView(
          doc: doc,
          workspace: wsById[doc.workspaceId],
          attachments: attachments,
          actions: actions,
          tags: tags,
          docTagIds: docTagIds,
          links: links,
        ),
      );
    }
    return views;
  }

  Future<DocumentView?> loadView(String id) async {
    final doc = await (db.select(
      db.documents,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (doc == null) return null;
    final ws = await (db.select(
      db.workspaces,
    )..where((t) => t.id.equals(doc.workspaceId))).getSingleOrNull();
    final attachments = await db.select(db.attachments).get();
    final actions = await db.select(db.actionItems).get();
    final tags = await db.select(db.tags).get();
    final docTags = await (db.select(
      db.documentTags,
    )..where((t) => t.documentId.equals(id))).get();
    final links = await db.select(db.documentLinks).get();
    final docTagIds = <String, Set<String>>{
      id: docTags
          .where((dt) => dt.isDeleted == 0)
          .map((dt) => dt.tagId)
          .toSet(),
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
    return all.where((v) => v.doc.isDeleted == 1).toList()
      ..sort((a, b) => (b.doc.deletedAt ?? 0).compareTo(a.doc.deletedAt ?? 0));
  }

  /// Resolves an explicit due date or derives one from the production
  /// calendar for workday-based deadlines (`issueDate + workdaysCount`).
  DateTime? _effectiveDueDate(DocumentDraft draft) {
    if (draft.dueDate != null) return draft.dueDate;
    if (draft.isPerpetual) return null;
    if (draft.deadlineMode == 'workdays' &&
        draft.issueDate != null &&
        (draft.workdaysCount ?? 0) > 0) {
      return computeDueDate(
        draft.issueDate,
        mode: 'workdays',
        workdaysCount: draft.workdaysCount,
      );
    }
    return null;
  }

  Future<DocumentView> createDocument(
    DocumentDraft draft, {
    bool isInbox = false,
  }) async {
    final workspaceId = draft.workspaceId ?? await defaultWorkspaceId();
    final id = _uuid.v4();
    final ts = _nowMs;
    final hlc = _todayClock;
    final effectiveDue = _effectiveDueDate(draft);
    final title = draft.title.trim().isEmpty
        ? 'Документ без названия'
        : draft.title.trim();
    final buffers =
        (draft.bufferDays.isEmpty ? defaultBuffers : [...draft.bufferDays])
          ..sort((a, b) => b.compareTo(a));
    await db
        .into(db.documents)
        .insert(
          DocumentsCompanion.insert(
            id: id,
            workspaceId: workspaceId,
            docType: draft.docType,
            title: title,
            docNumber: d.Value(_emptyToNull(draft.docNumber)),
            externalNumber: d.Value(_emptyToNull(draft.externalNumber)),
            issuer: d.Value(_emptyToNull(draft.issuer)),
            ownerName: d.Value(_emptyToNull(draft.ownerName)),
            category: d.Value(_emptyToNull(draft.category)),
            issueDate: d.Value(
              draft.issueDate == null ? null : dateToMs(draft.issueDate!),
            ),
            dueDate: d.Value(
              effectiveDue == null ? null : dateToMs(effectiveDue),
            ),
            leadTimeDays: d.Value(draft.leadTimeDays),
            isPerpetual: d.Value(draft.isPerpetual ? 1 : 0),
            deadlineMode: d.Value(draft.deadlineMode),
            workdaysCount: d.Value(draft.workdaysCount),
            bufferDaysJson: d.Value(jsonEncode(buffers)),
            statusOverride: d.Value(_emptyToNull(draft.statusOverride)),
            recurrenceRule: d.Value(_emptyToNull(draft.recurrenceRule)),
            estimatedCost: d.Value(draft.estimatedCost),
            currency: d.Value(draft.currency),
            costAmount: d.Value(draft.estimatedCost),
            costCurrency: d.Value(draft.currency),
            physicalLocation: d.Value(_emptyToNull(draft.physicalLocation)),
            custodyStatus: d.Value(draft.custodyStatus),
            custodyHolder: d.Value(_emptyToNull(draft.custodyHolder)),
            custodyGivenAt: d.Value(
              draft.custodyGivenAt == null
                  ? null
                  : dateToMs(draft.custodyGivenAt!),
            ),
            custodyReturnDue: d.Value(
              draft.custodyReturnDue == null
                  ? null
                  : dateToMs(draft.custodyReturnDue!),
            ),
            customFieldsJson: d.Value(jsonEncode(draft.customFields)),
            notes: d.Value(_emptyToNull(draft.notes)),
            isInbox: d.Value(isInbox || draft.isInbox ? 1 : 0),
            folderId: d.Value(draft.folderId),
            isArchived: d.Value(draft.isArchived == true ? 1 : 0),
            archivedAt: d.Value(
              draft.archivedAt == null ? null : dateToMs(draft.archivedAt!),
            ),
            physicalStatus: d.Value(draft.physicalStatus ?? 'unknown'),
            inventoryCode: d.Value(_emptyToNull(draft.inventoryCode)),
            retentionUntil: d.Value(
              draft.retentionUntil == null
                  ? null
                  : dateToMs(draft.retentionUntil!),
            ),
            isLocked: d.Value(draft.isLocked == true ? 1 : 0),
            isPinnedOffline: d.Value(draft.isPinnedOffline == true ? 1 : 0),
            autoRoutedRuleId: d.Value(_emptyToNull(draft.autoRoutedRuleId)),
            routingConfidence: d.Value(draft.routingConfidence),
            routingConfirmed: d.Value(draft.routingConfirmed == false ? 0 : 1),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
    await _audit(
      id,
      isInbox || draft.isInbox ? 'received' : 'created',
      payload: {'title': title},
    );
    if (draft.tags.isNotEmpty) {
      await setDocumentTags(id, draft.tags, silent: true);
    }
    await _logDocument(id);
    await _reindex(id);
    _changed();
    return (await loadView(id))!;
  }

  Future<DocumentView> updateDocument(String id, DocumentDraft draft) async {
    final existing = await (db.select(
      db.documents,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError('Документ не найден.');
    final hlc = _todayClock;
    final buffers =
        (draft.bufferDays.isEmpty ? defaultBuffers : [...draft.bufferDays])
          ..sort((a, b) => b.compareTo(a));
    final workspaceId = draft.workspaceId ?? existing.workspaceId;
    final effectiveDue = _effectiveDueDate(draft);
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(
      DocumentsCompanion(
        workspaceId: d.Value(workspaceId),
        docType: d.Value(draft.docType),
        title: d.Value(
          draft.title.trim().isEmpty ? existing.title : draft.title.trim(),
        ),
        docNumber: d.Value(_emptyToNull(draft.docNumber)),
        externalNumber: d.Value(_emptyToNull(draft.externalNumber)),
        issuer: d.Value(_emptyToNull(draft.issuer)),
        ownerName: d.Value(_emptyToNull(draft.ownerName)),
        category: d.Value(_emptyToNull(draft.category)),
        issueDate: d.Value(
          draft.issueDate == null ? null : dateToMs(draft.issueDate!),
        ),
        dueDate: d.Value(effectiveDue == null ? null : dateToMs(effectiveDue)),
        leadTimeDays: d.Value(draft.leadTimeDays),
        isPerpetual: d.Value(draft.isPerpetual ? 1 : 0),
        deadlineMode: d.Value(draft.deadlineMode),
        workdaysCount: d.Value(draft.workdaysCount),
        bufferDaysJson: d.Value(jsonEncode(buffers)),
        statusOverride: d.Value(_emptyToNull(draft.statusOverride)),
        recurrenceRule: d.Value(_emptyToNull(draft.recurrenceRule)),
        estimatedCost: d.Value(draft.estimatedCost),
        currency: d.Value(draft.currency),
        costAmount: d.Value(draft.estimatedCost),
        costCurrency: d.Value(draft.currency),
        physicalLocation: d.Value(_emptyToNull(draft.physicalLocation)),
        custodyStatus: d.Value(draft.custodyStatus),
        custodyHolder: d.Value(_emptyToNull(draft.custodyHolder)),
        custodyGivenAt: d.Value(
          draft.custodyGivenAt == null ? null : dateToMs(draft.custodyGivenAt!),
        ),
        custodyReturnDue: d.Value(
          draft.custodyReturnDue == null
              ? null
              : dateToMs(draft.custodyReturnDue!),
        ),
        customFieldsJson: d.Value(jsonEncode(draft.customFields)),
        notes: d.Value(_emptyToNull(draft.notes)),
        folderId: draft.folderId == null
            ? const d.Value.absent()
            : d.Value(draft.folderId),
        isArchived: draft.isArchived == null
            ? const d.Value.absent()
            : d.Value(draft.isArchived! ? 1 : 0),
        archivedAt: draft.archivedAt == null
            ? const d.Value.absent()
            : d.Value(dateToMs(draft.archivedAt!)),
        physicalStatus: draft.physicalStatus == null
            ? const d.Value.absent()
            : d.Value(draft.physicalStatus!),
        inventoryCode: draft.inventoryCode == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(draft.inventoryCode)),
        retentionUntil: draft.clearRetention
            ? const d.Value(null)
            : draft.retentionUntil == null
            ? const d.Value.absent()
            : d.Value(dateToMs(draft.retentionUntil!)),
        isLocked: draft.isLocked == null
            ? const d.Value.absent()
            : d.Value(draft.isLocked! ? 1 : 0),
        isPinnedOffline: draft.isPinnedOffline == null
            ? const d.Value.absent()
            : d.Value(draft.isPinnedOffline! ? 1 : 0),
        autoRoutedRuleId: draft.autoRoutedRuleId == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(draft.autoRoutedRuleId)),
        routingConfidence: draft.routingConfidence == null
            ? const d.Value.absent()
            : d.Value(draft.routingConfidence),
        routingConfirmed: draft.routingConfirmed == null
            ? const d.Value.absent()
            : d.Value(draft.routingConfirmed! ? 1 : 0),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await setDocumentTags(id, draft.tags, silent: true);
    final custodyChanged =
        existing.custodyStatus != draft.custodyStatus ||
        (existing.custodyHolder ?? '') != draft.custodyHolder.trim() ||
        existing.custodyGivenAt !=
            (draft.custodyGivenAt == null
                ? null
                : dateToMs(draft.custodyGivenAt!)) ||
        existing.custodyReturnDue !=
            (draft.custodyReturnDue == null
                ? null
                : dateToMs(draft.custodyReturnDue!));
    if (custodyChanged) {
      await _audit(
        id,
        'custody_changed',
        payload: {
          'from': existing.custodyStatus,
          'to': draft.custodyStatus,
          'holder': draft.custodyHolder.trim(),
          'return_due': draft.custodyReturnDue == null
              ? null
              : formatIsoDate(draft.custodyReturnDue!),
        },
      );
    }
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
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(
      changes.copyWith(hlcUpdatedAt: d.Value(hlc), updatedAt: d.Value(_nowMs)),
    );
    if (auditEvent != null) await _audit(id, auditEvent, payload: auditPayload);
    await _logDocument(id);
    await _reindex(id);
    _changed();
  }

  Future<void> setStatusOverride(String id, String? override) => patchDocument(
    id,
    DocumentsCompanion(statusOverride: d.Value(override)),
    auditEvent: 'status_changed',
    auditPayload: {'status_override': override},
  );

  Future<void> markinWork(String id) => setStatusOverride(id, 'in_progress');
  Future<void> markDone(String id) => setStatusOverride(id, 'done');
  Future<void> returnToWork(String id) => setStatusOverride(id, null);

  /// Archives a document into the archive tree (status archived + explicit
  /// `is_archived` flag/archivedAt/folder for the Archive module).
  Future<void> archiveDocument(String id, {String? folderId}) async {
    final now = _nowMs;
    await patchDocument(
      id,
      DocumentsCompanion(
        statusOverride: const d.Value('archived'),
        isArchived: const d.Value(1),
        archivedAt: d.Value(now),
        folderId: folderId == null ? const d.Value.absent() : d.Value(folderId),
      ),
      auditEvent: 'archived',
      auditPayload: {'folder_id': folderId, 'archived_at': now},
    );
  }

  /// Returns an archived document to the active Radar / registry.
  Future<void> unarchiveDocument(String id) async {
    await patchDocument(
      id,
      const DocumentsCompanion(
        statusOverride: d.Value(null),
        isArchived: d.Value(0),
        archivedAt: d.Value(null),
      ),
      auditEvent: 'unarchived',
    );
  }

  /// Moves a document to an archive folder (or roots it with null).
  Future<void> setDocumentFolder(String id, String? folderId) => patchDocument(
    id,
    DocumentsCompanion(
      folderId: folderId == null ? const d.Value(null) : d.Value(folderId),
    ),
    auditEvent: 'folder_changed',
    auditPayload: {'folder_id': folderId},
  );

  /// Legal Hold toggle (controller verifies the master password first).
  Future<void> setDocumentLegalHold(String id, bool locked) => patchDocument(
    id,
    DocumentsCompanion(isLocked: d.Value(locked ? 1 : 0)),
    auditEvent: 'legal_hold_changed',
    auditPayload: {'is_locked': locked},
  );

  Future<bool> isDocumentLocked(String id) async {
    final row = await (db.select(
      db.documents,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row?.isLocked == 1;
  }

  Future<void> _requireEditableDocument(String docId, String action) async {
    if (await isDocumentLocked(docId)) {
      throw StateError(
        'Документ защищён Legal Hold: $action запрещено до снятия блокировки мастер-паролем.',
      );
    }
  }

  Future<void> markInboxProcessed(String id) => patchDocument(
    id,
    const DocumentsCompanion(isInbox: d.Value(0)),
    auditEvent: 'inbox_processed',
  );

  Future<void> snoozeDueDate(String id, DateTime newDue) => patchDocument(
    id,
    DocumentsCompanion(dueDate: d.Value(dateToMs(newDue))),
    auditEvent: 'due_date_changed',
    auditPayload: {'due_date': formatIsoDate(newDue)},
  );

  Future<void> softDeleteDocument(String id) async {
    await _requireEditableDocument(id, 'удаление документа');
    final hlc = _todayClock;
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(
      DocumentsCompanion(
        isDeleted: const d.Value(1),
        deletedAt: d.Value(_nowMs),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _audit(id, 'deleted');
    await _logDocument(id, operation: 'delete');
    await _reindex(id);
    _changed();
  }

  Future<void> restoreDocument(String id) async {
    final hlc = _todayClock;
    await (db.update(db.documents)..where((t) => t.id.equals(id))).write(
      DocumentsCompanion(
        isDeleted: const d.Value(0),
        deletedAt: const d.Value(null),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _audit(id, 'restored');
    await _logDocument(id);
    await _reindex(id);
    _changed();
  }

  /// Permanently removes a document, its attachments, blobs, items and logs.
  Future<void> purgeDocument(String id) async {
    await _requireEditableDocument(id, 'безвозвратное удаление документа');
    final atts = await (db.select(
      db.attachments,
    )..where((t) => t.documentId.equals(id))).get();
    final items = await (db.select(
      db.actionItems,
    )..where((t) => t.documentId.equals(id))).get();
    final docTags = await (db.select(
      db.documentTags,
    )..where((t) => t.documentId.equals(id))).get();
    final links = await (db.select(
      db.documentLinks,
    )..where((t) => t.sourceDocId.equals(id) | t.targetDocId.equals(id))).get();
    final reqs = await (db.select(
      db.dossierRequirements,
    )..where((t) => t.linkedDocumentId.equals(id))).get();
    for (final item in items) {
      await _logChange(
        'action_item',
        item.id,
        table: 'action_items',
        pk: ['id'],
        pkValues: [item.id],
        operation: 'delete',
      );
    }
    for (final dt in docTags) {
      await _logChange(
        'document_tag',
        '${dt.documentId}|${dt.tagId}',
        table: 'document_tags',
        pk: ['document_id', 'tag_id'],
        pkValues: [dt.documentId, dt.tagId],
        operation: 'delete',
      );
    }
    for (final link in links) {
      await _logChange(
        'link',
        link.id,
        table: 'document_links',
        pk: ['id'],
        pkValues: [link.id],
        operation: 'delete',
      );
    }
    for (final att in atts) {
      await _deleteBlobIfUnreferenced(
        att.blobUuid,
        excludingAttachmentId: att.id,
      );
      if ((att.thumbBlobUuid ?? '').isNotEmpty) {
        await _deleteBlobIfUnreferenced(
          att.thumbBlobUuid!,
          excludingAttachmentId: att.id,
        );
      }
      await _logChange(
        'attachment',
        att.id,
        table: 'attachments',
        pk: ['id'],
        pkValues: [att.id],
        operation: 'delete',
      );
    }
    // Tombstone so other devices purge their copy of the document too.
    await _logDocument(id, operation: 'delete');
    await db.removeFromFts(id);
    await (db.delete(
      db.attachments,
    )..where((t) => t.documentId.equals(id))).go();
    await (db.delete(
      db.actionItems,
    )..where((t) => t.documentId.equals(id))).go();
    await (db.delete(
      db.documentTags,
    )..where((t) => t.documentId.equals(id))).go();
    await (db.delete(
      db.auditEntries,
    )..where((t) => t.documentId.equals(id))).go();
    await (db.delete(
      db.documentLinks,
    )..where((t) => t.sourceDocId.equals(id) | t.targetDocId.equals(id))).go();
    for (final req in reqs) {
      await (db.update(
        db.dossierRequirements,
      )..where((t) => t.id.equals(req.id))).write(
        DossierRequirementsCompanion(
          linkedDocumentId: const d.Value(null),
          hlcUpdatedAt: d.Value(_todayClock),
          updatedAt: d.Value(_nowMs),
        ),
      );
      await _logChange(
        'dossier_req',
        req.id,
        table: 'dossier_requirements',
        pk: ['id'],
        pkValues: [req.id],
      );
    }
    await (db.delete(db.documents)..where((t) => t.id.equals(id))).go();
    _changed();
  }

  /// Permanently removes trashed documents older than 90 days (spec section 6.1).
  Future<int> purgeExpiredTrash({int olderThanDays = 90}) async {
    final cutoff = _nowMs - olderThanDays * 24 * 3600 * 1000;
    final deleted = await (db.select(
      db.documents,
    )..where((t) => t.isDeleted.equals(1))).get();
    var removed = 0;
    for (final doc in deleted) {
      if (doc.isLocked == 1) continue;
      if ((doc.deletedAt ?? 0) <= cutoff) {
        await purgeDocument(doc.id);
        removed++;
      }
    }
    return removed;
  }

  Future<int> emptyTrash() async {
    final deleted = await (db.select(
      db.documents,
    )..where((t) => t.isDeleted.equals(1))).get();
    var count = 0;
    for (final doc in deleted) {
      if (doc.isLocked == 1) continue;
      await purgeDocument(doc.id);
      count++;
    }
    return count;
  }

  Future<DocumentView> duplicateDocument(
    String id, {
    bool copySuffix = true,
  }) async {
    final src = await loadView(id);
    if (src == null) throw StateError('Документ не найден.');
    final draft = draftFromView(src);
    final copy = await createDocument(
      DocumentDraft(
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
        custodyGivenAt: draft.custodyGivenAt,
        custodyReturnDue: draft.custodyReturnDue,
        customFields: draft.customFields,
        notes: draft.notes,
        tags: draft.tags,
        folderId: draft.folderId,
        isArchived: false,
        physicalStatus: draft.physicalStatus,
        inventoryCode: draft.inventoryCode,
        retentionUntil: draft.retentionUntil,
        isLocked: false,
        isPinnedOffline: draft.isPinnedOffline,
        routingConfirmed: true,
      ),
    );
    await addLink(sourceDocId: copy.id, targetDocId: id, linkType: 'related');
    return copy;
  }

  /// Creates a new version of the document: copies requisites (fresh status)
  /// and connects it to the previous one as a replacement. Attachments are
  /// intentionally not copied.
  Future<DocumentView> createNewVersion(
    String id, {
    DateTime? newIssueDate,
    DateTime? newDueDate,
  }) async {
    final src = await loadView(id);
    if (src == null) throw StateError('Документ не найден.');
    final draft = draftFromView(src);
    final created = await createDocument(
      DocumentDraft(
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
        custodyHolder: draft.custodyHolder,
        custodyGivenAt: draft.custodyGivenAt,
        custodyReturnDue: draft.custodyReturnDue,
        customFields: draft.customFields,
        tags: draft.tags,
        notes: draft.notes,
        folderId: draft.folderId,
        isArchived: false,
        physicalStatus: draft.physicalStatus,
        inventoryCode: draft.inventoryCode,
        retentionUntil: draft.retentionUntil,
        isLocked: false,
        isPinnedOffline: draft.isPinnedOffline,
        routingConfirmed: true,
      ),
    );
    await patchDocument(
      created.id,
      DocumentsCompanion(parentVersionId: d.Value(id)),
    );
    await addLink(
      sourceDocId: created.id,
      targetDocId: id,
      linkType: 'version',
    );
    if (src.traffic.status != TrafficStatus.archived) {
      await archiveDocument(id, folderId: src.doc.folderId);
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
    estimatedCost: v.effectiveCost,
    currency: v.effectiveCurrency,
    physicalLocation: v.doc.physicalLocation ?? '',
    custodyStatus: v.doc.custodyStatus,
    custodyHolder: v.doc.custodyHolder ?? '',
    custodyGivenAt: msToDate(v.doc.custodyGivenAt),
    custodyReturnDue: msToDate(v.doc.custodyReturnDue),
    customFields: _decodeMap(v.doc.customFieldsJson),
    notes: v.doc.notes ?? '',
    tags: v.tags.map((t) => t.name).toList(),
    folderId: v.doc.folderId,
    isArchived: v.doc.isArchived == 1,
    archivedAt: msToDate(v.doc.archivedAt),
    physicalStatus: v.doc.physicalStatus,
    inventoryCode: v.doc.inventoryCode ?? '',
    retentionUntil: msToDate(v.doc.retentionUntil),
    isLocked: v.doc.isLocked == 1,
    isPinnedOffline: v.doc.isPinnedOffline == 1,
    autoRoutedRuleId: v.doc.autoRoutedRuleId,
    routingConfidence: v.doc.routingConfidence,
    routingConfirmed: v.doc.routingConfirmed == 1,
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
    return tags.where((t) => t.isDeleted == 0).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  static String? _normalizeTagColor(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return null;
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) {
      throw const FormatException('Цвет тега должен быть в формате #RRGGBB.');
    }
    return value.toUpperCase();
  }

  static String _normalizeTagName(String raw) => raw
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase()
      .replaceAll('ё', 'е');

  /// Number of live (non-deleted) documents carrying each tag.
  Future<Map<String, int>> tagUsageCounts() async {
    final docs = await (db.select(
      db.documents,
    )..where((d) => d.isDeleted.equals(0))).get();
    final docIds = docs.map((d) => d.id).toSet();
    final links = await (db.select(
      db.documentTags,
    )..where((t) => t.isDeleted.equals(0))).get();
    final counts = <String, int>{};
    for (final link in links) {
      if (!docIds.contains(link.documentId)) continue;
      counts[link.tagId] = (counts[link.tagId] ?? 0) + 1;
    }
    return counts;
  }

  /// Changes the colour of a tag (`#RRGGBB`, or null to clear it).
  Future<Tag> updateTagColor(String id, String? colorHex) async {
    final tag = await (db.select(
      db.tags,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (tag == null || tag.isDeleted != 0) {
      throw StateError('Тег не найден.');
    }
    final clean = _normalizeTagColor(colorHex);
    final hlc = _todayClock;
    await (db.update(db.tags)..where((t) => t.id.equals(id))).write(
      TagsCompanion(colorHex: d.Value(clean), hlcUpdatedAt: d.Value(hlc)),
    );
    await _logChange('tag', id, table: 'tags', pk: ['id'], pkValues: [id]);
    _changed();
    return (await (db.select(
      db.tags,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  /// Renames a tag. If another live tag already has the same normalized name
  /// (case/ё-insensitive), the source tag is merged into it (documents keep
  /// the tag, duplicate links are collapsed) and the existing tag is
  /// returned. A tombstoned tag with that name is resurrected and merged into
  /// so the UNIQUE constraint on `tags.name` is never violated.
  Future<Tag> renameTag(String id, String rawName) async {
    final name = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) throw ArgumentError('Пустое имя тега');
    final source = await (db.select(
      db.tags,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (source == null || source.isDeleted != 0) {
      throw StateError('Тег не найден.');
    }
    if (source.name == name) return source;
    final normalized = _normalizeTagName(name);
    final allRows = await db.select(db.tags).get();
    final activeCollision = allRows
        .where(
          (t) =>
              t.id != id &&
              t.isDeleted == 0 &&
              _normalizeTagName(t.name) == normalized,
        )
        .firstOrNull;
    if (activeCollision != null) {
      // Keep the target's existing spelling: `tags.name` is UNIQUE and the
      // tombstoned source row still holds its old name after the merge.
      await mergeTags(id, activeCollision.id);
      return (await (db.select(
        db.tags,
      )..where((t) => t.id.equals(activeCollision.id))).getSingle());
    }
    final tombstone = allRows
        .where(
          (t) =>
              t.id != id &&
              t.isDeleted != 0 &&
              _normalizeTagName(t.name) == normalized,
        )
        .firstOrNull;
    if (tombstone != null) {
      final hlc = _todayClock;
      await (db.update(db.tags)..where((t) => t.id.equals(tombstone.id))).write(
        TagsCompanion(isDeleted: const d.Value(0), hlcUpdatedAt: d.Value(hlc)),
      );
      await _logChange(
        'tag',
        tombstone.id,
        table: 'tags',
        pk: ['id'],
        pkValues: [tombstone.id],
      );
      await mergeTags(id, tombstone.id);
      return (await (db.select(
        db.tags,
      )..where((t) => t.id.equals(tombstone.id))).getSingle());
    }
    final hlc = _todayClock;
    await (db.update(db.tags)..where((t) => t.id.equals(id))).write(
      TagsCompanion(name: d.Value(name), hlcUpdatedAt: d.Value(hlc)),
    );
    await _logChange('tag', id, table: 'tags', pk: ['id'], pkValues: [id]);
    final affected = await (db.select(
      db.documentTags,
    )..where((t) => t.tagId.equals(id) & t.isDeleted.equals(0))).get();
    for (final link in affected) {
      await _reindex(link.documentId);
    }
    _changed();
    return (await (db.select(
      db.tags,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  /// Merges [sourceId] into [targetId]: every document tagged with source
  /// receives target instead, duplicate links collapse, source tag is
  /// tombstoned, and sync changelog entries are written for both sides.
  Future<Tag> mergeTags(String sourceId, String targetId) async {
    if (sourceId == targetId) {
      final only = await (db.select(
        db.tags,
      )..where((t) => t.id.equals(targetId))).getSingleOrNull();
      if (only == null) throw StateError('Тег не найден.');
      return only;
    }
    final source = await (db.select(
      db.tags,
    )..where((t) => t.id.equals(sourceId))).getSingleOrNull();
    final target = await (db.select(
      db.tags,
    )..where((t) => t.id.equals(targetId))).getSingleOrNull();
    if (source == null || source.isDeleted != 0) {
      throw StateError('Исходный тег не найден.');
    }
    if (target == null || target.isDeleted != 0) {
      throw StateError('Целевой тег не найден.');
    }
    final affectedDocs = <String>{};
    final sourceLinks = await (db.select(
      db.documentTags,
    )..where((t) => t.tagId.equals(sourceId))).get();
    for (final link in sourceLinks) {
      if (link.isDeleted != 0) continue;
      final docId = link.documentId;
      affectedDocs.add(docId);
      final targetLink =
          await (db.select(db.documentTags)..where(
                (t) => t.documentId.equals(docId) & t.tagId.equals(targetId),
              ))
              .getSingleOrNull();
      if (targetLink == null) {
        final hlc = _todayClock;
        await db
            .into(db.documentTags)
            .insert(
              DocumentTagsCompanion.insert(
                documentId: docId,
                tagId: targetId,
                hlcUpdatedAt: hlc,
              ),
            );
        await _logChange(
          'document_tag',
          '$docId|$targetId',
          table: 'document_tags',
          pk: ['document_id', 'tag_id'],
          pkValues: [docId, targetId],
        );
      } else if (targetLink.isDeleted != 0) {
        final hlc = _todayClock;
        await (db.update(db.documentTags)..where(
              (t) => t.documentId.equals(docId) & t.tagId.equals(targetId),
            ))
            .write(
              DocumentTagsCompanion(
                isDeleted: const d.Value(0),
                hlcUpdatedAt: d.Value(hlc),
              ),
            );
        await _logChange(
          'document_tag',
          '$docId|$targetId',
          table: 'document_tags',
          pk: ['document_id', 'tag_id'],
          pkValues: [docId, targetId],
        );
      }
      final hlc = _todayClock;
      await (db.update(db.documentTags)..where(
            (t) => t.documentId.equals(docId) & t.tagId.equals(sourceId),
          ))
          .write(
            DocumentTagsCompanion(
              isDeleted: const d.Value(1),
              hlcUpdatedAt: d.Value(hlc),
            ),
          );
      await _logChange(
        'document_tag',
        '$docId|$sourceId',
        table: 'document_tags',
        pk: ['document_id', 'tag_id'],
        pkValues: [docId, sourceId],
        operation: 'delete',
      );
    }
    final hlc = _todayClock;
    await (db.update(db.tags)..where((t) => t.id.equals(sourceId))).write(
      TagsCompanion(isDeleted: const d.Value(1), hlcUpdatedAt: d.Value(hlc)),
    );
    await _logChange(
      'tag',
      sourceId,
      table: 'tags',
      pk: ['id'],
      pkValues: [sourceId],
      operation: 'delete',
    );
    for (final docId in affectedDocs) {
      await _reindex(docId);
    }
    _changed();
    return (await (db.select(
      db.tags,
    )..where((t) => t.id.equals(targetId))).getSingle());
  }

  /// Tombstones a tag and removes it from all documents (synced).
  Future<void> deleteTag(String id) async {
    final tag = await (db.select(
      db.tags,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (tag == null || tag.isDeleted != 0) {
      throw StateError('Тег не найден.');
    }
    final affected = await (db.select(
      db.documentTags,
    )..where((t) => t.tagId.equals(id) & t.isDeleted.equals(0))).get();
    for (final link in affected) {
      final hlc = _todayClock;
      await (db.update(db.documentTags)..where(
            (t) => t.documentId.equals(link.documentId) & t.tagId.equals(id),
          ))
          .write(
            DocumentTagsCompanion(
              isDeleted: const d.Value(1),
              hlcUpdatedAt: d.Value(hlc),
            ),
          );
      await _logChange(
        'document_tag',
        '${link.documentId}|$id',
        table: 'document_tags',
        pk: ['document_id', 'tag_id'],
        pkValues: [link.documentId, id],
        operation: 'delete',
      );
    }
    final hlc = _todayClock;
    await (db.update(db.tags)..where((t) => t.id.equals(id))).write(
      TagsCompanion(isDeleted: const d.Value(1), hlcUpdatedAt: d.Value(hlc)),
    );
    await _logChange(
      'tag',
      id,
      table: 'tags',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
    for (final link in affected) {
      await _reindex(link.documentId);
    }
    _changed();
  }

  Future<Tag> ensureTag(String rawName) async {
    final name = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) throw ArgumentError('Пустое имя тега');
    final normalized = _normalizeTagName(name);
    final all = await db.select(db.tags).get();
    final existing =
        all.where((t) => _normalizeTagName(t.name) == normalized).toList()
          ..sort((a, b) => a.isDeleted.compareTo(b.isDeleted));
    if (existing.isNotEmpty) {
      final tag = existing.first;
      if (tag.isDeleted == 1) {
        final hlc = _todayClock;
        await (db.update(db.tags)..where((t) => t.id.equals(tag.id))).write(
          TagsCompanion(
            isDeleted: const d.Value(0),
            hlcUpdatedAt: d.Value(hlc),
          ),
        );
        await _logChange(
          'tag',
          tag.id,
          table: 'tags',
          pk: ['id'],
          pkValues: [tag.id],
        );
        return (await (db.select(
          db.tags,
        )..where((t) => t.id.equals(tag.id))).getSingle());
      }
      return tag;
    }
    // Deterministic UUIDv5 from the normalized tag name: two devices creating
    // the same tag independently converge on the same tag id during sync.
    final id = _uuid.v5(Namespace.url.value, 'docradar:tag:$normalized');
    final hlc = _todayClock;
    await db
        .into(db.tags)
        .insert(
          TagsCompanion.insert(
            id: id,
            name: name,
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
          ),
        );
    await _logChange('tag', id, table: 'tags', pk: ['id'], pkValues: [id]);
    return (await (db.select(
      db.tags,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> setDocumentTags(
    String docId,
    Iterable<String> rawNames, {
    bool silent = false,
  }) async {
    final names = rawNames
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final tags = <Tag>[];
    for (final n in names) {
      tags.add(await ensureTag(n));
    }
    final wantedIds = tags.map((e) => e.id).toSet();
    final current = await (db.select(
      db.documentTags,
    )..where((t) => t.documentId.equals(docId))).get();
    final currentIds = current.map((e) => e.tagId).toSet();
    for (final id in wantedIds.difference(currentIds)) {
      final hlc = _todayClock;
      await db
          .into(db.documentTags)
          .insert(
            DocumentTagsCompanion.insert(
              documentId: docId,
              tagId: id,
              hlcUpdatedAt: hlc,
            ),
            mode: d.InsertMode.insertOrReplace,
          );
      await _logChange(
        'document_tag',
        '$docId|$id',
        table: 'document_tags',
        pk: ['document_id', 'tag_id'],
        pkValues: [docId, id],
      );
    }
    for (final ct in current) {
      final shouldBeActive = wantedIds.contains(ct.tagId);
      if (shouldBeActive && ct.isDeleted != 0) {
        final hlc = _todayClock;
        await (db.update(db.documentTags)..where(
              (t) => t.documentId.equals(docId) & t.tagId.equals(ct.tagId),
            ))
            .write(
              DocumentTagsCompanion(
                isDeleted: const d.Value(0),
                hlcUpdatedAt: d.Value(hlc),
              ),
            );
        await _logChange(
          'document_tag',
          '$docId|${ct.tagId}',
          table: 'document_tags',
          pk: ['document_id', 'tag_id'],
          pkValues: [docId, ct.tagId],
        );
      } else if (!shouldBeActive && ct.isDeleted == 0) {
        final hlc = _todayClock;
        await (db.update(db.documentTags)..where(
              (t) => t.documentId.equals(docId) & t.tagId.equals(ct.tagId),
            ))
            .write(
              DocumentTagsCompanion(
                isDeleted: const d.Value(1),
                hlcUpdatedAt: d.Value(hlc),
              ),
            );
        await _logChange(
          'document_tag',
          '$docId|${ct.tagId}',
          table: 'document_tags',
          pk: ['document_id', 'tag_id'],
          pkValues: [docId, ct.tagId],
          operation: 'delete',
        );
      }
    }
    await _reindex(docId);
    if (!silent) _changed();
  }

  // ---------------------------------------------------------------------------
  // Links
  // ---------------------------------------------------------------------------

  static const linkTypeLabels = <String, String>{
    'response_to': 'Ответ на письмо',
    'amendment_to': 'Допсоглашение к',
    'proof_for': 'Подтверждение для',
    'related': 'Связано с',
    'version': 'Предыдущая версия',
    'replacement': 'Заменяет документ',
    'addendum': 'Дополнение / приложение',
    'response': 'Ответ на письмо',
    'basis': 'Основание',
  };

  /// Link types offered in the UI (section 3.2 of the specification).
  static const specLinkTypes = [
    'response_to',
    'amendment_to',
    'proof_for',
    'related',
  ];

  Future<DocumentLink> addLink({
    required String sourceDocId,
    required String targetDocId,
    required String linkType,
  }) async {
    if (sourceDocId == targetDocId)
      throw StateError('Нельзя связать документ сам с собой.');
    final existing =
        await (db.select(db.documentLinks)..where(
              (t) =>
                  t.sourceDocId.equals(sourceDocId) &
                  t.targetDocId.equals(targetDocId),
            ))
            .get();
    if (existing.isNotEmpty) {
      if (existing.first.isDeleted == 1) {
        final hlc = _todayClock;
        await (db.update(
          db.documentLinks,
        )..where((t) => t.id.equals(existing.first.id))).write(
          DocumentLinksCompanion(
            isDeleted: const d.Value(0),
            linkType: d.Value(linkType),
            hlcUpdatedAt: d.Value(hlc),
          ),
        );
        await _logChange(
          'link',
          existing.first.id,
          table: 'document_links',
          pk: ['id'],
          pkValues: [existing.first.id],
        );
        _changed();
      }
      return (await (db.select(
        db.documentLinks,
      )..where((t) => t.id.equals(existing.first.id))).getSingle());
    }
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db
        .into(db.documentLinks)
        .insert(
          DocumentLinksCompanion.insert(
            id: id,
            sourceDocId: sourceDocId,
            targetDocId: targetDocId,
            linkType: linkType,
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            createdAt: _nowMs,
          ),
        );
    await _logChange(
      'link',
      id,
      table: 'document_links',
      pk: ['id'],
      pkValues: [id],
    );
    await _audit(
      sourceDocId,
      'linked',
      payload: {'target_doc_id': targetDocId, 'link_type': linkType},
    );
    _changed();
    return (await (db.select(
      db.documentLinks,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> removeLink(String linkId) async {
    final hlc = _todayClock;
    await (db.update(
      db.documentLinks,
    )..where((t) => t.id.equals(linkId))).write(
      DocumentLinksCompanion(
        isDeleted: const d.Value(1),
        hlcUpdatedAt: d.Value(hlc),
      ),
    );
    await _logChange(
      'link',
      linkId,
      table: 'document_links',
      pk: ['id'],
      pkValues: [linkId],
      operation: 'delete',
    );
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
    final existing = await (db.select(
      db.actionItems,
    )..where((t) => t.documentId.equals(docId))).get();
    final id = _uuid.v4();
    final hlc = _todayClock;
    final dueMs = dateToMs(dueDate);
    await db
        .into(db.actionItems)
        .insert(
          ActionItemsCompanion.insert(
            id: id,
            documentId: docId,
            itemNumber: d.Value(
              _emptyToNull(itemNumber) ??
                  '${existing.where((a) => a.isDeleted == 0).length + 1}',
            ),
            description: description.trim(),
            assignee: d.Value(_emptyToNull(assignee)),
            originalDueDate: d.Value(dueMs),
            dueDate: dueMs,
            notes: d.Value(_emptyToNull(notes)),
            sortOrder: d.Value(existing.length),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            updatedAt: _nowMs,
          ),
        );
    await _logChange(
      'action_item',
      id,
      table: 'action_items',
      pk: ['id'],
      pkValues: [id],
    );
    await _audit(
      docId,
      'item_added',
      actionItemId: id,
      payload: {'description': description, 'due': formatIsoDate(dueDate)},
    );
    await _logDocument(docId);
    _changed();
    return (await (db.select(
      db.actionItems,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateActionItem(
    String id, {
    String? itemNumber,
    String? description,
    String? assignee,
    DateTime? dueDate,
    String? notes,
  }) async {
    final item = await (db.select(
      db.actionItems,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(
      ActionItemsCompanion(
        itemNumber: itemNumber == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(itemNumber)),
        description: description == null
            ? const d.Value.absent()
            : d.Value(description.trim()),
        assignee: assignee == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(assignee)),
        dueDate: dueDate == null
            ? const d.Value.absent()
            : d.Value(dateToMs(dueDate)),
        originalDueDate: dueDate == null
            ? const d.Value.absent()
            : d.Value(item.originalDueDate ?? dateToMs(dueDate)),
        notes: notes == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(notes)),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'action_item',
      id,
      table: 'action_items',
      pk: ['id'],
      pkValues: [id],
    );
    await _logDocument(item.documentId);
    _changed();
  }

  Future<void> setActionItemStatus(String id, String status) async {
    final item = await (db.select(
      db.actionItems,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(
      ActionItemsCompanion(
        status: d.Value(status),
        completedAt: d.Value(status == 'done' ? _nowMs : null),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'action_item',
      id,
      table: 'action_items',
      pk: ['id'],
      pkValues: [id],
    );
    await _audit(
      item.documentId,
      status == 'done' ? 'item_done' : 'item_reopened',
      actionItemId: id,
    );
    await _logDocument(item.documentId);
    _changed();
  }

  Future<void> deleteActionItem(String id) async {
    final item = await (db.select(
      db.actionItems,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(
      ActionItemsCompanion(
        isDeleted: const d.Value(1),
        deletedAt: d.Value(_nowMs),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await (db.update(db.attachments)..where((t) => t.actionItemId.equals(id)))
        .write(const AttachmentsCompanion(actionItemId: d.Value(null)));
    await _logChange(
      'action_item',
      id,
      table: 'action_items',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
    await _logDocument(item.documentId);
    _changed();
  }

  /// Restores a soft-deleted action item (used by the «Отменить» snackbar).
  Future<void> restoreActionItem(String id) async {
    final item = await (db.select(
      db.actionItems,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) return;
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(
      ActionItemsCompanion(
        isDeleted: const d.Value(0),
        deletedAt: const d.Value(null),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'action_item',
      id,
      table: 'action_items',
      pk: ['id'],
      pkValues: [id],
    );
    await _logDocument(item.documentId);
    _changed();
  }

  /// Bulk add action items from a multi-line paste (section 3.2).
  Future<List<ActionItem>> addActionItemsBulk(
    String docId,
    String raw, {
    required DateTime defaultDue,
    String? assignee,
  }) async {
    final parsed = parseBulkActionItems(raw);
    final added = <ActionItem>[];
    for (final p in parsed) {
      added.add(
        await addActionItem(
          docId,
          itemNumber: p.itemNumber,
          description: p.description,
          assignee: assignee,
          dueDate: defaultDue,
        ),
      );
    }
    if (added.isNotEmpty) {
      await _audit(
        docId,
        'comment',
        payload: {'bulk_items_added': added.length},
      );
    }
    return added;
  }

  /// Extends the deadline of an action item ("Ходатайство о продлении"),
  /// preserving `original_due_date`, optionally attaching a proof document and
  /// always recording a `deadline_extended` audit entry.
  Future<void> extendActionItemDeadline(
    String id,
    DateTime newDue, {
    String? reason,
    File? proofFile,
  }) async {
    final item = await (db.select(
      db.actionItems,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (item == null) throw StateError('Пункт предписания не найден.');
    final oldDue = msToDate(item.dueDate);
    final hlc = _todayClock;
    await (db.update(db.actionItems)..where((t) => t.id.equals(id))).write(
      ActionItemsCompanion(
        dueDate: d.Value(dateToMs(newDue)),
        originalDueDate: d.Value(item.originalDueDate ?? item.dueDate),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'action_item',
      id,
      table: 'action_items',
      pk: ['id'],
      pkValues: [id],
    );
    if (proofFile != null) {
      final r = await addAttachmentFile(
        item.documentId,
        proofFile,
        role: 'proof',
        actionItemId: id,
      );
      if (r.duplicateAttachment != null &&
          r.duplicateAttachment!.documentId == item.documentId) {
        await setAttachmentRole(
          r.duplicateAttachment!.id,
          'proof',
          actionItemId: id,
        );
      }
    }
    await _audit(
      item.documentId,
      'deadline_extended',
      actionItemId: id,
      payload: {
        'from': oldDue == null ? null : formatIsoDate(oldDue),
        'to': formatIsoDate(newDue),
        'reason': _emptyToNull(reason),
        if (proofFile != null)
          'proof_filename': proofFile.uri.pathSegments.last,
      },
    );
    await _logDocument(item.documentId);
    _changed();
  }

  /// Attaches a proof file (акт, фотоотчёт, письмо) to an action item.
  Future<AttachmentAddResult> addProofToActionItem(
    String docId,
    String itemId,
    File file, {
    String? filename,
  }) => addAttachmentFile(
    docId,
    file,
    filename: filename,
    role: 'proof',
    actionItemId: itemId,
  );

  /// "Закрыть ответом" for incoming correspondence (section 3.2): stores the
  /// outgoing number, send method, response and receipt attachments, writes an
  /// audit entry and marks the card as done.
  Future<DocumentView> closeCorrespondence(
    String docId, {
    required String outgoingNumber,
    required DateTime sentDate,
    required String method,
    String? trackNumber,
    File? responseFile,
    File? receiptFile,
    String? comment,
  }) async {
    final view = await loadView(docId);
    if (view == null) throw StateError('Документ не найден.');
    await patchDocument(
      docId,
      DocumentsCompanion(
        externalNumber: d.Value(_emptyToNull(outgoingNumber)),
        statusOverride: const d.Value('done'),
      ),
      auditEvent: 'closed',
      auditPayload: {
        'outgoing_number': outgoingNumber.trim(),
        'sent_date': formatIsoDate(sentDate),
        'method': method,
        'track_number': _emptyToNull(trackNumber),
        'comment': _emptyToNull(comment),
      },
    );
    if (responseFile != null) {
      final r = await addAttachmentFile(docId, responseFile, role: 'response');
      if (r.duplicateAttachment != null &&
          r.duplicateAttachment!.documentId == docId) {
        await setAttachmentRole(r.duplicateAttachment!.id, 'response');
      }
    }
    if (receiptFile != null) {
      final r = await addAttachmentFile(docId, receiptFile, role: 'receipt');
      if (r.duplicateAttachment != null &&
          r.duplicateAttachment!.documentId == docId) {
        await setAttachmentRole(r.duplicateAttachment!.id, 'receipt');
      }
    }
    _changed();
    return (await loadView(docId))!;
  }

  /// "Выполнено в этом периоде" for recurring cards: attaches an optional
  /// proof and moves `due_date` to the next RRULE occurrence. When the rule's
  /// UNTIL has passed the card is marked done.
  Future<DocumentView> completeRecurring(
    String docId, {
    DateTime? completedOn,
    String? note,
    File? proofFile,
  }) async {
    final view = await loadView(docId);
    if (view == null) throw StateError('Документ не найден.');
    final doneOn = dateOnly(completedOn ?? today);
    final currentDue = msToDate(view.doc.dueDate) ?? doneOn;
    final rule = RecurrenceRule.parse(view.doc.recurrenceRule);
    final next = rule.nextOccurrence(currentDue, completedAt: doneOn);
    await patchDocument(
      docId,
      DocumentsCompanion(
        dueDate: next == null
            ? const d.Value.absent()
            : d.Value(dateToMs(next)),
        statusOverride: next == null
            ? const d.Value('done')
            : const d.Value(null),
      ),
      auditEvent: 'recurring_done',
      auditPayload: {
        'completed_on': formatIsoDate(doneOn),
        'previous_due': formatIsoDate(currentDue),
        'next_due': next == null ? null : formatIsoDate(next),
        'rule': rule.toRRule(),
        'note': _emptyToNull(note),
      },
    );
    if (proofFile != null) {
      await addAttachmentFile(docId, proofFile, role: 'proof');
    }
    _changed();
    return (await loadView(docId))!;
  }

  /// Returns groups of active attachments that share the same SHA-256 hash.
  /// Used by the Duplicate Finder screen to clean up exact file duplicates
  /// that arrived via sync or older builds.
  Future<List<DuplicateFileGroup>> duplicateFileGroups() async {
    final atts = await (db.select(
      db.attachments,
    )..where((t) => t.isDeleted.equals(0))).get();
    final bySha = <String, List<Attachment>>{};
    for (final a in atts) {
      if (a.sha256Hash.trim().isEmpty) continue;
      bySha.putIfAbsent(a.sha256Hash, () => []).add(a);
    }
    if (bySha.values.every((g) => g.length < 2)) return const [];
    final allViews = await loadAllViews();
    final viewById = {for (final v in allViews) v.id: v};
    final out = <DuplicateFileGroup>[];
    for (final entry in bySha.entries) {
      if (entry.value.length < 2) continue;
      final views = <String, DocumentView>{};
      for (final a in entry.value) {
        final v = viewById[a.documentId];
        if (v != null) views[v.id] = v;
      }
      out.add(
        DuplicateFileGroup(
          sha256: entry.key,
          attachments: [...entry.value],
          views: views,
        ),
      );
    }
    out.sort((a, b) => b.attachments.length.compareTo(a.attachments.length));
    return out;
  }

  /// Returns groups of active cards that share a non-empty document number
  /// and (when present) issue date.
  Future<List<DuplicateCardGroup>> duplicateCardGroups() async {
    final all = await loadAllViews();
    final byKey = <String, List<DocumentView>>{};
    for (final v in all) {
      if (v.doc.isDeleted != 0 || v.isInbox) continue;
      final num = (v.doc.docNumber ?? '').trim().toLowerCase().replaceAll(
        'ё',
        'е',
      );
      if (num.isEmpty) continue;
      final issue = v.doc.issueDate == null ? '' : '${v.doc.issueDate}';
      final key = '$num|$issue';
      byKey.putIfAbsent(key, () => []).add(v);
    }
    final out = <DuplicateCardGroup>[];
    for (final entry in byKey.entries) {
      if (entry.value.length < 2) continue;
      final list = [
        ...entry.value,
      ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      out.add(DuplicateCardGroup(key: entry.key, views: list));
    }
    out.sort((a, b) => b.views.length.compareTo(a.views.length));
    return out;
  }

  /// Logical duplicate detection: same non-empty document number and issue
  /// date (section 5.3).
  Future<List<DocumentView>> findLogicalDuplicates({
    required String docNumber,
    DateTime? issueDate,
    String? excludeId,
  }) async {
    final number = docNumber.trim().toLowerCase().replaceAll('ё', 'е');
    if (number.isEmpty) return const [];
    final all = await loadAllViews();
    return all.where((v) {
      if (v.id == excludeId) return false;
      if (v.doc.isDeleted != 0) return false;
      final n = (v.doc.docNumber ?? '').trim().toLowerCase().replaceAll(
        'ё',
        'е',
      );
      if (n != number) return false;
      if (issueDate != null) return v.doc.issueDate == dateToMs(issueDate);
      return true;
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Attachments
  // ---------------------------------------------------------------------------

  static Future<String> hashFile(File file) =>
      Isolate.run(() => sha256File(file));

  Future<AttachmentAddResult> addAttachmentFile(
    String docId,
    File source, {
    String? filename,
    String? mimeType,
    String role = 'primary',
    String? parentAttachmentId,
    String? actionItemId,
    int pageCount = 1,
    bool skipDuplicateCheck = false,
  }) async {
    await _requireEditableDocument(docId, 'добавление вложений');
    final name = (filename ?? source.uri.pathSegments.last).trim();
    final sha = await hashFile(source);
    final existingRaw = skipDuplicateCheck
        ? const <Attachment>[]
        : await (db.select(
                db.attachments,
              )..where((t) => t.sha256Hash.equals(sha) & t.isDeleted.equals(0)))
              .get();
    // Attachments on cards in the Trash must not block re-importing a file.
    final existing = <Attachment>[];
    for (final a in existingRaw) {
      final doc = await (db.select(
        db.documents,
      )..where((t) => t.id.equals(a.documentId))).getSingleOrNull();
      if (doc != null && doc.isDeleted == 0) existing.add(a);
    }
    // The same signature bytes may legitimately be attached to another
    // document/parent; only a duplicate inside the same document is skipped.
    final duplicateMatches = role == 'signature'
        ? existing.where((a) => a.documentId == docId).toList()
        : existing;
    if (duplicateMatches.isNotEmpty) {
      final dup = duplicateMatches.first;
      return AttachmentAddResult(
        duplicateAttachment: dup,
        duplicateView: await loadView(dup.documentId),
      );
    }
    final stored = await blobs.encryptFile(source, dek);
    final id = _uuid.v4();
    final hlc = _todayClock;
    final list = await (db.select(
      db.attachments,
    )..where((t) => t.documentId.equals(docId))).get();
    final all = await (db.select(
      db.attachments,
    )..where((t) => t.sha256Hash.equals(sha))).get();
    // A previously deleted attachment may have kept its blob; reuse it if present.
    final reusable = all
        .where((a) => a.isDeleted == 1 && blobs.exists(a.blobUuid))
        .toList();
    var blobUuid = stored.blobUuid;
    var nonce = stored.nonceB64;
    var size = stored.sizeBytes;
    String? thumbBlobUuid;
    String? thumbNonceB64;
    if (reusable.isNotEmpty) {
      blobUuid = reusable.first.blobUuid;
      nonce = reusable.first.nonceB64;
      size = reusable.first.sizeBytes;
      thumbBlobUuid = reusable.first.thumbBlobUuid;
      thumbNonceB64 = reusable.first.thumbNonceB64;
      await blobs.deleteBlob(stored.blobUuid);
    }
    final finalMime = mimeType ?? guessMimeType(name);
    var resolvedPageCount = pageCount;
    Uint8List? sourceBytes;
    if (finalMime == 'application/pdf' || name.toLowerCase().endsWith('.pdf')) {
      try {
        sourceBytes = await source.readAsBytes();
        final pages = await PdfRenderService.pdfPageCount(sourceBytes);
        if (pages > 0) resolvedPageCount = pages;
      } catch (_) {}
    }
    if ((thumbBlobUuid ?? '').isEmpty) {
      try {
        Uint8List? thumb;
        // Prefer compact WebP (spec: <= 30 KB); fall back to the legacy JPEG
        // pipeline when the format is not decodable or pdfium is unavailable.
        try {
          thumb = await ThumbnailGenerator.generateWebP(
            sourceBytes ?? await source.readAsBytes(),
            mimeType: finalMime,
            filename: name,
          );
        } catch (_) {
          thumb = null;
        }
        thumb ??= await PdfRenderService.thumbnailBytes(
          source,
          mimeType: finalMime,
          filename: name,
        );
        if (thumb != null) {
          final storedThumb = await blobs.encryptBytes(thumb, dek);
          thumbBlobUuid = storedThumb.blobUuid;
          thumbNonceB64 = storedThumb.nonceB64;
        }
      } catch (_) {}
    }
    await db
        .into(db.attachments)
        .insert(
          AttachmentsCompanion.insert(
            id: id,
            documentId: docId,
            actionItemId: d.Value(actionItemId),
            role: d.Value(role),
            parentAttachmentId: d.Value(parentAttachmentId),
            originalFilename: name.isEmpty ? 'file.bin' : name,
            mimeType: finalMime,
            sizeBytes: size,
            pageCount: d.Value(resolvedPageCount < 1 ? 1 : resolvedPageCount),
            blobUuid: blobUuid,
            thumbBlobUuid: d.Value(thumbBlobUuid),
            thumbNonceB64: d.Value(thumbNonceB64),
            nonceB64: nonce,
            sha256Hash: sha,
            sortOrder: d.Value(list.where((a) => a.isDeleted == 0).length),
            ocrStatus: d.Value('pending'),
            lastAccessedAt: d.Value(_nowMs),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            createdAt: _nowMs,
          ),
        );
    await _logChange(
      'attachment',
      id,
      table: 'attachments',
      pk: ['id'],
      pkValues: [id],
    );
    await _audit(
      docId,
      'attachment_added',
      actionItemId: actionItemId,
      payload: {'filename': name, 'size': size, 'role': role},
    );
    await _reindex(docId);
    _changed();
    final att = await (db.select(
      db.attachments,
    )..where((t) => t.id.equals(id))).getSingle();
    return AttachmentAddResult(attachment: att);
  }

  /// Registers an attachment whose DRB1-encrypted blob was produced outside
  /// this process (browser Zero-Knowledge upload). The server never sees the
  /// plaintext; metadata checks the blob exists and its size matches.
  Future<AttachmentAddResult> addEncryptedBlobAttachment(
    String docId, {
    required String blobUuid,
    required String filename,
    required String mimeType,
    required String nonceB64,
    required String sha256,
    required int sizeBytes,
    int plainBytes = 0,
    String role = 'primary',
    String? parentAttachmentId,
    int pageCount = 1,
    bool syncedToPrimary = false,
  }) async {
    await _requireEditableDocument(docId, 'добавление вложений');
    if (!RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(blobUuid)) {
      throw const FormatException('Некорректный идентификатор файла.');
    }
    final blob = blobs.blobFile(blobUuid);
    if (!blob.existsSync()) {
      throw StateError('Зашифрованный файл не найден.');
    }
    if (sizeBytes > 0 && await blob.length() != sizeBytes) {
      throw StateError('Размер загруженного файла не совпадает.');
    }
    final id = _uuid.v4();
    final hlc = _todayClock;
    final list = await (db.select(
      db.attachments,
    )..where((t) => t.documentId.equals(docId))).get();
    await db
        .into(db.attachments)
        .insert(
          AttachmentsCompanion.insert(
            id: id,
            documentId: docId,
            role: d.Value(role),
            parentAttachmentId: d.Value(parentAttachmentId),
            originalFilename: filename,
            mimeType: mimeType.isEmpty ? guessMimeType(filename) : mimeType,
            sizeBytes: sizeBytes > 0 ? sizeBytes : await blob.length(),
            pageCount: d.Value(pageCount),
            blobUuid: blobUuid,
            nonceB64: nonceB64,
            sha256Hash: sha256,
            sortOrder: d.Value(list.where((a) => a.isDeleted == 0).length),
            ocrStatus: d.Value('pending'),
            localState: const d.Value('available'),
            isCachedLocally: const d.Value(1),
            syncedToPrimary: d.Value(syncedToPrimary ? 1 : 0),
            lastAccessedAt: d.Value(_nowMs),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            createdAt: _nowMs,
          ),
        );
    await _logChange(
      'attachment',
      id,
      table: 'attachments',
      pk: ['id'],
      pkValues: [id],
    );
    await _audit(
      docId,
      'attachment_added',
      payload: {
        'filename': filename,
        'size': sizeBytes,
        'role': role,
        'source': 'web',
      },
    );
    await _reindex(docId);
    _changed();
    final att = await (db.select(
      db.attachments,
    )..where((t) => t.id.equals(id))).getSingle();
    return AttachmentAddResult(attachment: att);
  }

  Future<AttachmentAddResult> addAttachmentBytes(
    String docId,
    Uint8List bytes, {
    required String filename,
    String? mimeType,
    String role = 'primary',
    String? parentAttachmentId,
    String? actionItemId,
    int pageCount = 1,
  }) async {
    blobs.tempDir.createSync(recursive: true);
    final tmp = File(
      '${blobs.tempDir.path}${Platform.pathSeparator}upload_${_uuid.v4()}_${filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}',
    );
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      return await addAttachmentFile(
        docId,
        tmp,
        filename: filename,
        mimeType: mimeType,
        role: role,
        parentAttachmentId: parentAttachmentId,
        actionItemId: actionItemId,
        pageCount: pageCount,
      );
    } finally {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> addExistingAttachmentToDocument(
    String docId,
    String existingAttachmentId, {
    String role = 'primary',
    String? parentAttachmentId,
    String? actionItemId,
  }) async {
    await _requireEditableDocument(docId, 'копирование вложения');
    final src = await (db.select(
      db.attachments,
    )..where((t) => t.id.equals(existingAttachmentId))).getSingleOrNull();
    if (src == null) return;
    if (src.documentId == docId) return;
    final id = _uuid.v4();
    final hlc = _todayClock;
    final list = await (db.select(
      db.attachments,
    )..where((t) => t.documentId.equals(docId))).get();
    await db
        .into(db.attachments)
        .insert(
          AttachmentsCompanion.insert(
            id: id,
            documentId: docId,
            actionItemId: d.Value(actionItemId),
            role: d.Value(role),
            parentAttachmentId: d.Value(
              parentAttachmentId ?? src.parentAttachmentId,
            ),
            originalFilename: src.originalFilename,
            mimeType: src.mimeType,
            sizeBytes: src.sizeBytes,
            pageCount: d.Value(src.pageCount),
            blobUuid: src.blobUuid,
            thumbBlobUuid: d.Value(src.thumbBlobUuid),
            thumbNonceB64: d.Value(src.thumbNonceB64),
            nonceB64: src.nonceB64,
            sha256Hash: src.sha256Hash,
            localState: d.Value(src.localState),
            sortOrder: d.Value(list.where((a) => a.isDeleted == 0).length),
            ocrStatus: d.Value(src.ocrStatus),
            ocrQualityScore: d.Value(src.ocrQualityScore),
            ocrTextGz: d.Value(src.ocrTextGz),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            createdAt: _nowMs,
          ),
        );
    await _logChange(
      'attachment',
      id,
      table: 'attachments',
      pk: ['id'],
      pkValues: [id],
    );
    await _audit(
      docId,
      'attachment_added',
      payload: {
        'filename': src.originalFilename,
        'shared_from': src.documentId,
      },
    );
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
    final att = await (db.select(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (att == null) return;
    final gz = Uint8List.fromList(gzip.encode(utf8.encode(ocrText)));
    final hlc = _todayClock;
    await (db.update(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).write(
      AttachmentsCompanion(
        ocrTextGz: d.Value(gz),
        ocrQualityScore: d.Value(qualityScore),
        ocrStatus: d.Value(status ?? 'done'),
        pageCount: pageCount == null
            ? const d.Value.absent()
            : d.Value(pageCount),
        hlcUpdatedAt: d.Value(hlc),
      ),
    );
    await _logChange(
      'attachment',
      attachmentId,
      table: 'attachments',
      pk: ['id'],
      pkValues: [attachmentId],
    );
    await _reindex(att.documentId);
    _changed();
  }

  Future<void> removeAttachment(String attachmentId) async {
    final att = await (db.select(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (att == null) return;
    await _requireEditableDocument(att.documentId, 'удаление вложения');
    final hlc = _todayClock;
    await (db.update(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).write(
      AttachmentsCompanion(
        isDeleted: const d.Value(1),
        deletedAt: d.Value(_nowMs),
        hlcUpdatedAt: d.Value(hlc),
      ),
    );
    // Soft-delete attached signatures too (the FK cascade only fires on a
    // physical DELETE), so no orphan .sig remains in the card/ZIP.
    final children =
        await (db.select(db.attachments)..where(
              (t) =>
                  t.parentAttachmentId.equals(attachmentId) &
                  t.isDeleted.equals(0),
            ))
            .get();
    for (final child in children) {
      await (db.update(
        db.attachments,
      )..where((t) => t.id.equals(child.id))).write(
        AttachmentsCompanion(
          isDeleted: const d.Value(1),
          deletedAt: d.Value(_nowMs),
          hlcUpdatedAt: d.Value(hlc),
        ),
      );
      await _deleteBlobIfUnreferenced(
        child.blobUuid,
        excludingAttachmentId: child.id,
      );
      await _logChange(
        'attachment',
        child.id,
        table: 'attachments',
        pk: ['id'],
        pkValues: [child.id],
        operation: 'delete',
      );
    }
    await _deleteBlobIfUnreferenced(
      att.blobUuid,
      excludingAttachmentId: attachmentId,
    );
    final thumb = att.thumbBlobUuid;
    if (thumb != null && thumb.isNotEmpty) {
      final refs =
          await (db.select(db.attachments)..where(
                (t) => t.thumbBlobUuid.equals(thumb) & t.isDeleted.equals(0),
              ))
              .get();
      if (refs.where((a) => a.id != attachmentId).isEmpty)
        await blobs.deleteBlob(thumb);
    }
    await _logChange(
      'attachment',
      attachmentId,
      table: 'attachments',
      pk: ['id'],
      pkValues: [attachmentId],
      operation: 'delete',
    );
    await _audit(
      att.documentId,
      'attachment_removed',
      payload: {'filename': att.originalFilename},
    );
    await _reindex(att.documentId);
    _changed();
  }

  Future<void> setAttachmentRole(
    String attachmentId,
    String role, {
    String? actionItemId,
    bool clearActionItem = false,
  }) async {
    final att = await (db.select(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (att == null) return;
    await _requireEditableDocument(att.documentId, 'изменение вложения');
    final hlc = _todayClock;
    await (db.update(
      db.attachments,
    )..where((t) => t.id.equals(attachmentId))).write(
      AttachmentsCompanion(
        role: d.Value(role),
        actionItemId: clearActionItem
            ? const d.Value(null)
            : (actionItemId == null
                  ? const d.Value.absent()
                  : d.Value(actionItemId)),
        hlcUpdatedAt: d.Value(hlc),
      ),
    );
    await _logChange(
      'attachment',
      attachmentId,
      table: 'attachments',
      pk: ['id'],
      pkValues: [attachmentId],
    );
    _changed();
  }

  Future<void> _deleteBlobIfUnreferenced(
    String blobUuid, {
    String? excludingAttachmentId,
  }) async {
    final refs = await (db.select(
      db.attachments,
    )..where((t) => t.blobUuid.equals(blobUuid) & t.isDeleted.equals(0))).get();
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
    final rows = await (db.select(
      db.auditEntries,
    )..where((t) => t.documentId.equals(documentId))).get();
    return rows..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// Global activity journal across all documents, newest first.
  Future<List<AuditEntry>> recentAudit({int limit = 400}) async {
    final rows = await db
        .customSelect(
          'SELECT * FROM audit_log ORDER BY created_at DESC LIMIT ?',
          variables: [d.Variable(limit)],
        )
        .get();
    return rows.map((r) {
      final m = r.data;
      return AuditEntry(
        id: m['id'].toString(),
        documentId: m['document_id'].toString(),
        actionItemId: m['action_item_id']?.toString(),
        eventType: m['event_type'].toString(),
        payloadJson: (m['payload_json'] ?? '{}').toString(),
        hlcUpdatedAt: m['hlc_updated_at'].toString(),
        originDeviceId: m['origin_device_id'].toString(),
        createdAt: (m['created_at'] as num?)?.toInt() ?? 0,
      );
    }).toList();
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
    'ocr_applied' => 'Подставлены данные из OCR',
    'item_added' => 'Добавлен пункт предписания',
    'item_done' => 'Пункт исполнен',
    'item_reopened' => 'Пункт возвращён в работу',
    'deadline_extended' => 'Продлён срок пункта (ходатайство)',
    'closed' => 'Закрыто ответом',
    'recurring_done' => 'Выполнено в периоде, срок сдвинут',
    'custody_changed' => 'Изменено местонахождение оригинала',
    'comment' => 'Комментарий',
    'linked' => 'Добавлена связь',
    'link_removed' => 'Связь удалена',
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
    final list = await (db.select(
      db.dossiers,
    )..orderBy([(t) => d.OrderingTerm.desc(t.isPinned)])).get();
    return list.where((e) => e.isDeleted == 0).toList();
  }

  Future<Dossier> createDossier({
    required String name,
    String? description,
    String? ownerFilter,
    String? workspaceId,
    String? templateId,
  }) async {
    final ws = workspaceId ?? await defaultWorkspaceId();
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db
        .into(db.dossiers)
        .insert(
          DossiersCompanion.insert(
            id: id,
            workspaceId: ws,
            name: name.trim(),
            description: d.Value(_emptyToNull(description)),
            ownerFilter: d.Value(_emptyToNull(ownerFilter)),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            updatedAt: _nowMs,
          ),
        );
    await _logChange(
      'dossier',
      id,
      table: 'dossiers',
      pk: ['id'],
      pkValues: [id],
    );
    if (templateId != null) {
      final tpl = dossierTemplates.where((t) => t.id == templateId);
      if (tpl.isNotEmpty) {
        var order = 0;
        for (final item in tpl.first.items) {
          await addRequirement(
            id,
            item.title,
            ruleJson: item.rule,
            mandatory: item.mandatory,
            sortOrder: order++,
          );
        }
      }
    }
    _changed();
    return (await (db.select(
      db.dossiers,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateDossier(
    String id, {
    String? name,
    String? description,
    String? ownerFilter,
    bool? isPinned,
  }) async {
    final hlc = _todayClock;
    await (db.update(db.dossiers)..where((t) => t.id.equals(id))).write(
      DossiersCompanion(
        name: name == null ? const d.Value.absent() : d.Value(name.trim()),
        description: description == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(description)),
        ownerFilter: ownerFilter == null
            ? const d.Value.absent()
            : d.Value(_emptyToNull(ownerFilter)),
        isPinned: isPinned == null
            ? const d.Value.absent()
            : d.Value(isPinned ? 1 : 0),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'dossier',
      id,
      table: 'dossiers',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
  }

  Future<void> deleteDossier(String id) async {
    final hlc = _todayClock;
    await (db.update(db.dossiers)..where((t) => t.id.equals(id))).write(
      DossiersCompanion(
        isDeleted: const d.Value(1),
        deletedAt: d.Value(_nowMs),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'dossier',
      id,
      table: 'dossiers',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
    _changed();
  }

  Future<List<DossierRequirement>> requirementsFor(String dossierId) async {
    final list = await (db.select(
      db.dossierRequirements,
    )..where((t) => t.dossierId.equals(dossierId))).get();
    return list.where((r) => r.isDeleted == 0).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  Future<DossierRequirement> addRequirement(
    String dossierId,
    String title, {
    String? ruleJson,
    bool mandatory = true,
    int? sortOrder,
  }) async {
    final existing = await (db.select(
      db.dossierRequirements,
    )..where((t) => t.dossierId.equals(dossierId))).get();
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db
        .into(db.dossierRequirements)
        .insert(
          DossierRequirementsCompanion.insert(
            id: id,
            dossierId: dossierId,
            title: title.trim().isEmpty ? 'Требование' : title.trim(),
            autoMatchRuleJson: d.Value(_emptyToNull(ruleJson)),
            isMandatory: d.Value(mandatory ? 1 : 0),
            sortOrder: d.Value(sortOrder ?? existing.length),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            updatedAt: _nowMs,
          ),
        );
    await _logChange(
      'dossier_req',
      id,
      table: 'dossier_requirements',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
    return (await (db.select(
      db.dossierRequirements,
    )..where((t) => t.id.equals(id))).getSingle());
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
    await (db.update(
      db.dossierRequirements,
    )..where((t) => t.id.equals(id))).write(
      DossierRequirementsCompanion(
        title: title == null ? const d.Value.absent() : d.Value(title.trim()),
        linkedDocumentId: clearLink
            ? const d.Value(null)
            : (linkedDocumentId == null
                  ? const d.Value.absent()
                  : d.Value(_emptyToNull(linkedDocumentId))),
        autoMatchRuleJson: clearRule
            ? const d.Value(null)
            : (ruleJson == null
                  ? const d.Value.absent()
                  : d.Value(_emptyToNull(ruleJson))),
        isMandatory: mandatory == null
            ? const d.Value.absent()
            : d.Value(mandatory ? 1 : 0),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'dossier_req',
      id,
      table: 'dossier_requirements',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
  }

  Future<void> deleteRequirement(String id) async {
    final hlc = _todayClock;
    await (db.update(
      db.dossierRequirements,
    )..where((t) => t.id.equals(id))).write(
      DossierRequirementsCompanion(
        isDeleted: const d.Value(1),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'dossier_req',
      id,
      table: 'dossier_requirements',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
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
    if ((rule.category ?? '').isNotEmpty &&
        (v.doc.category ?? '').trim().toLowerCase() !=
            rule.category!.trim().toLowerCase())
      return false;
    if ((rule.docType ?? '').isNotEmpty && v.doc.docType != rule.docType)
      return false;
    if ((rule.tag ?? '').isNotEmpty &&
        !v.tags.any((t) => t.name.toLowerCase() == rule.tag!.toLowerCase()))
      return false;
    if ((rule.titleContains ?? '').isNotEmpty &&
        !v.title
            .toLowerCase()
            .replaceAll('ё', 'е')
            .contains(rule.titleContains!.toLowerCase().replaceAll('ё', 'е')))
      return false;
    if ((rule.keyword ?? '').isNotEmpty &&
        !haystack.contains(rule.keyword!.toLowerCase().replaceAll('ё', 'е')))
      return false;
    return true;
  }

  Future<DossierMatrix> computeDossierMatrix(
    String dossierId, {
    List<DocumentView>? allViews,
  }) async {
    final dossier = await (db.select(
      db.dossiers,
    )..where((t) => t.id.equals(dossierId))).getSingle();
    final reqs = await requirementsFor(dossierId);
    final views = allViews ?? await loadAllViews();
    final byId = {for (final v in views) v.id: v};
    final owner = (dossier.ownerFilter ?? '').trim().toLowerCase();
    final scoped = owner.isEmpty
        ? views
        : views
              .where(
                (v) => (v.doc.ownerName ?? '').toLowerCase().contains(owner),
              )
              .toList();
    final candidates = scoped
        .where(
          (v) =>
              v.traffic.status != TrafficStatus.archived &&
              v.traffic.status != TrafficStatus.done,
        )
        .toList();

    bool isExpired(DocumentView v) => v.traffic.status == TrafficStatus.overdue;

    final rows = <DossierRequirementStatus>[];
    for (final req in reqs) {
      if ((req.linkedDocumentId ?? '').isNotEmpty &&
          byId.containsKey(req.linkedDocumentId)) {
        final v = byId[req.linkedDocumentId]!;
        rows.add(
          DossierRequirementStatus(
            requirement: req,
            document: v,
            matchedBy: 'Связан вручную',
            isExpired: isExpired(v),
          ),
        );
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
        rows.add(
          DossierRequirementStatus(
            requirement: req,
            document: best,
            matchedBy: 'Автоподбор: ${rule.labelRu}',
            isExpired: isExpired(best),
          ),
        );
      }
    }
    return DossierMatrix(
      dossier: dossier,
      rows: rows,
      candidateDocuments: candidates,
    );
  }

  // ---------------------------------------------------------------------------
  // Saved presets
  // ---------------------------------------------------------------------------

  Future<List<SavedPreset>> savedPresets([String? presetType]) async {
    final list = await db.select(db.savedPresets).get();
    return list.where((p) {
      if (p.isDeleted != 0) return false;
      if (presetType == null) return true;
      if (p.presetType == presetType) return true;
      // Backward compatibility: earlier builds stored registry filters under
      // preset_type = 'registry' instead of the spec's 'view_filter'.
      if (presetType == 'view_filter' && p.presetType == 'registry')
        return true;
      return false;
    }).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  static const pinnedPresetType = 'pinned_document';

  /// Document ids currently pinned to the dashboard, stored as synced
  /// `saved_presets` rows (`preset_type = 'pinned_document'`) so no schema
  /// migration is needed and pins follow the user between devices.
  Future<Set<String>> pinnedDocumentIds() async {
    final presets = await savedPresets(pinnedPresetType);
    final out = <String>{};
    for (final p in presets) {
      try {
        final cfg = jsonDecode(p.configJson);
        if (cfg is Map) {
          final docId = cfg['document_id']?.toString().trim() ?? '';
          if (docId.isNotEmpty) out.add(docId);
        }
      } catch (_) {}
    }
    return out;
  }

  Future<bool> isDocumentPinned(String docId) async =>
      (await pinnedDocumentIds()).contains(docId);

  /// Pins or unpins [docId]. Returns the new pinned state. Stale/duplicate pin
  /// rows for the same document are cleaned up on toggle.
  Future<bool> togglePinnedDocument(String docId) async {
    final existing = <SavedPreset>[];
    for (final p in await savedPresets(pinnedPresetType)) {
      try {
        final cfg = jsonDecode(p.configJson);
        if (cfg is Map && cfg['document_id']?.toString() == docId) {
          existing.add(p);
        }
      } catch (_) {}
    }
    if (existing.isNotEmpty) {
      for (final p in existing) {
        await deletePreset(p.id);
      }
      return false;
    }
    final view = await loadView(docId);
    if (view == null) throw StateError('Документ не найден.');
    await savePreset(pinnedPresetType, view.title, {'document_id': docId});
    return true;
  }

  static const reminderSnoozePresetType = 'reminder_snooze';

  /// Active per-document reminder snoozes: document id → `until_ms`.
  /// Stored in synced `saved_presets` (encrypted at rest) so snoozes follow
  /// the user across devices without a schema migration.
  Future<Map<String, int>> reminderSnoozes() async {
    final presets = await savedPresets(reminderSnoozePresetType);
    final out = <String, int>{};
    for (final p in presets) {
      try {
        final cfg = jsonDecode(p.configJson);
        if (cfg is! Map) continue;
        final docId = cfg['document_id']?.toString().trim() ?? '';
        final until = (cfg['until_ms'] as num?)?.toInt();
        if (docId.isEmpty || until == null) continue;
        if (until > (out[docId] ?? 0)) out[docId] = until;
      } catch (_) {}
    }
    return out;
  }

  /// Snoozes all deadline notifications for [docId] until [until].
  Future<void> snoozeReminder(String docId, DateTime until) async {
    final view = await loadView(docId);
    if (view == null) throw StateError('Документ не найден.');
    final existing = <SavedPreset>[];
    for (final p in await savedPresets(reminderSnoozePresetType)) {
      try {
        final cfg = jsonDecode(p.configJson);
        if (cfg is Map && cfg['document_id']?.toString() == docId) {
          existing.add(p);
        }
      } catch (_) {}
    }
    final config = {
      'document_id': docId,
      'until_ms': until.millisecondsSinceEpoch,
    };
    if (existing.isNotEmpty) {
      await updatePreset(existing.first.id, 'Напоминание отложено', config);
      for (final extra in existing.skip(1)) {
        await deletePreset(extra.id);
      }
    } else {
      await savePreset(
        reminderSnoozePresetType,
        'Напоминание отложено',
        config,
      );
    }
  }

  /// Removes the reminder snooze for [docId] (notifications become active on
  /// the next plan rebuild).
  Future<void> clearReminderSnooze(String docId) async {
    for (final p in await savedPresets(reminderSnoozePresetType)) {
      try {
        final cfg = jsonDecode(p.configJson);
        if (cfg is Map && cfg['document_id']?.toString() == docId) {
          await deletePreset(p.id);
        }
      } catch (_) {}
    }
  }

  Future<SavedPreset> savePreset(
    String presetType,
    String name,
    Map<String, dynamic> config,
  ) async {
    final id = _uuid.v4();
    final hlc = _todayClock;
    await db
        .into(db.savedPresets)
        .insert(
          SavedPresetsCompanion.insert(
            id: id,
            presetType: presetType,
            name: name.trim(),
            configJson: jsonEncode(config),
            hlcUpdatedAt: hlc,
            originDeviceId: deviceId,
            updatedAt: _nowMs,
          ),
        );
    await _logChange(
      'preset',
      id,
      table: 'saved_presets',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
    return (await (db.select(
      db.savedPresets,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  /// Appends a free-form comment to a document's append-only audit trail.
  Future<void> updatePreset(
    String id,
    String name,
    Map<String, dynamic> config,
  ) async {
    final hlc = _todayClock;
    await (db.update(db.savedPresets)..where((t) => t.id.equals(id))).write(
      SavedPresetsCompanion(
        name: d.Value(name.trim()),
        configJson: d.Value(jsonEncode(config)),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'preset',
      id,
      table: 'saved_presets',
      pk: ['id'],
      pkValues: [id],
    );
    _changed();
  }

  Future<void> addComment(String documentId, String text) async {
    final clean = text.trim();
    if (clean.isEmpty)
      throw const FormatException('Комментарий не может быть пустым.');
    final view = await loadView(documentId);
    if (view == null) throw StateError('Документ не найден.');
    await _audit(documentId, 'comment', payload: {'text': clean});
    _changed();
  }

  Future<void> deletePreset(String id) async {
    final hlc = _todayClock;
    await (db.update(db.savedPresets)..where((t) => t.id.equals(id))).write(
      SavedPresetsCompanion(
        isDeleted: const d.Value(1),
        hlcUpdatedAt: d.Value(hlc),
        updatedAt: d.Value(_nowMs),
      ),
    );
    await _logChange(
      'preset',
      id,
      table: 'saved_presets',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Filtering, sorting, search
  // ---------------------------------------------------------------------------

  static String guessMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.eml')) return 'message/rfc822';
    if (lower.endsWith('.sig')) return 'application/pkcs7-signature';
    if (lower.endsWith('.p7s')) return 'application/pkcs7-signature';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic')) return 'image/heic';
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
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
    try {
      final custom = jsonDecode(v.doc.customFieldsJson);
      if (custom is Map) {
        for (final key in const [
          'inn',
          'ogrn',
          'kpp',
          'snils',
          'bik',
          'bank_account',
          'birth_date',
          'vin',
          'vehicle_plate',
          'passport',
          'counterparty',
          'address',
          'phone',
          'email',
          'vehicle_model',
          'policy_number',
          'cadastral_number',
          'case_number',
          'period_start',
          'period_end',
          'signatory',
          'vat_rate',
          'vat_amount',
        ]) {
          final value = custom[key];
          if (value != null && value.toString().trim().isNotEmpty) {
            b.write(' ');
            b.write(value);
          }
        }
      }
    } catch (_) {}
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

  static List<String> _tokenizeQuery(String raw) {
    final tokens = <String>[];
    final re = RegExp(r'(?:[A-Za-zА-Яа-яЁё]+:)?(?:"[^"]*"|\S+)');
    for (final m in re.allMatches(raw.trim())) {
      tokens.add(m.group(0)!);
    }
    return tokens;
  }

  static TrafficStatus? _parseStatusOp(String value) {
    final v = value.trim().toLowerCase().replaceAll('ё', 'е');
    return switch (v) {
      'overdue' || 'просрочено' || 'просрочен' => TrafficStatus.overdue,
      'critical' || 'критично' => TrafficStatus.critical,
      'warning' || 'скоро' => TrafficStatus.warning,
      'ok' || 'норма' || 'в норме' => TrafficStatus.ok,
      'in_progress' ||
      'inprogress' ||
      'в работе' ||
      'в_работе' => TrafficStatus.inProgress,
      'done' || 'исполнено' => TrafficStatus.done,
      'archived' || 'архив' || 'в архиве' => TrafficStatus.archived,
      _ => null,
    };
  }

  /// Evaluates a `due:<30d` / `due:<=0d` / `due:>7d` / `due:today` expression.
  static bool _matchesDueExpr(DocumentView v, String expr, DateTime today) {
    final due = v.effectiveDueDate;
    if (due == null) return false;
    final e = expr.trim().toLowerCase();
    if (e == 'today' || e == 'сегодня')
      return calendarDaysBetween(today, due) == 0;
    if (e == 'overdue' || e == 'просрочено') return v.daysLeft < 0;
    final m = RegExp(r'^(<=|>=|<|>|=)?\s*(-?\d+)\s*(d|д|дн|дней|дня)?$')
        .firstMatch(e);
    if (m == null) return false;
    final op = m.group(1) ?? '=';
    final n = int.parse(m.group(2)!);
    final days = v.daysLeft;
    return switch (op) {
      '<' => days < n,
      '<=' => days <= n,
      '>' => days > n,
      '>=' => days >= n,
      _ => days == n,
    };
  }

  Future<List<DocumentView>> filterViews(
    List<DocumentView> views,
    DocumentFilter filter,
  ) async {
    final rawTokens = _tokenizeQuery(filter.query);
    final statusOps = <TrafficStatus>{};
    final ownerOps = <String>[];
    final tagOps = <String>[];
    final typeOps = <String>[];
    final dueOps = <String>[];
    bool? noProof;
    final freeTokens = <String>[];

    for (final token in rawTokens) {
      final idx = token.indexOf(':');
      final isOperator = idx > 0 && !token.startsWith('"');
      if (!isOperator) {
        freeTokens.add(
          token.replaceAll('"', '').toLowerCase().replaceAll('ё', 'е'),
        );
        continue;
      }
      final key = token.substring(0, idx).toLowerCase();
      var value = token.substring(idx + 1).trim();
      if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
        value = value.substring(1, value.length - 1);
      }
      switch (key) {
        case 'status':
        case 'статус':
          final s = _parseStatusOp(value);
          if (s != null) statusOps.add(s);
          break;
        case 'owner':
        case 'владелец':
          if (value.isNotEmpty)
            ownerOps.add(value.toLowerCase().replaceAll('ё', 'е'));
          break;
        case 'tag':
        case 'тег':
          if (value.isNotEmpty)
            tagOps.add(value.toLowerCase().replaceAll('ё', 'е'));
          break;
        case 'type':
        case 'тип':
          if (value.isNotEmpty) typeOps.add(value.toLowerCase());
          break;
        case 'due':
        case 'срок':
          if (value.isNotEmpty) dueOps.add(value);
          break;
        case 'noproof':
        case 'бездоказательств':
          final v = value.toLowerCase();
          noProof =
              v.isEmpty ||
              !(v == 'false' || v == '0' || v == 'no' || v == 'нет');
          break;
        default:
          // Unknown prefix: treat as plain text.
          freeTokens.add(token.toLowerCase().replaceAll('ё', 'е'));
      }
    }

    final freeQuery = freeTokens.join(' ').trim();
    Set<String>? ftsIds;
    if (freeQuery.isNotEmpty) {
      try {
        ftsIds = (await db.ftsSearch(freeQuery)).toSet();
      } catch (_) {
        ftsIds = null;
      }
    }
    final today = this.today;
    final result = <DocumentView>[];
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      final s = v.status;
      if (!filter.includeArchived && s == TrafficStatus.archived) continue;
      if (!filter.includeDone && s == TrafficStatus.done) continue;
      if (filter.statuses.isNotEmpty && !filter.statuses.contains(s)) continue;
      if (statusOps.isNotEmpty && !statusOps.contains(s)) continue;
      if (filter.category != null && (v.doc.category ?? '') != filter.category)
        continue;
      if (filter.docType != null && v.doc.docType != filter.docType) continue;
      if (typeOps.isNotEmpty && !typeOps.contains(v.doc.docType.toLowerCase()))
        continue;
      if (filter.workspaceId != null && v.doc.workspaceId != filter.workspaceId)
        continue;
      if (filter.owner != null && (v.doc.ownerName ?? '') != filter.owner)
        continue;
      if (ownerOps.isNotEmpty) {
        final owner = (v.doc.ownerName ?? '').toLowerCase().replaceAll(
          'ё',
          'е',
        );
        if (!ownerOps.every(owner.contains)) continue;
      }
      if (filter.tagId != null) {
        final wanted = filter.tagId!.trim().toLowerCase().replaceAll('ё', 'е');
        if (!v.tags.any(
          (t) =>
              t.id == filter.tagId ||
              t.name.toLowerCase().replaceAll('ё', 'е') == wanted,
        )) {
          continue;
        }
      }
      if (tagOps.isNotEmpty) {
        final names = v.tags
            .map((t) => t.name.toLowerCase().replaceAll('ё', 'е'))
            .toList();
        if (!tagOps.every(names.contains)) continue;
      }
      if (noProof != null) {
        final hasProof = v.attachments.any(
          (a) => a.role == 'proof' && a.isDeleted == 0,
        );
        if (noProof && hasProof) continue;
        if (!noProof && !hasProof) continue;
      }
      if (dueOps.isNotEmpty &&
          !dueOps.every((e) => _matchesDueExpr(v, e, today)))
        continue;
      if (filter.onlyInbox && v.doc.isInbox != 1) continue;
      if (filter.onlyWithDeadline && v.effectiveDueDate == null) continue;
      if (filter.costWindowDays != null) {
        final cost = v.effectiveCost;
        final due = v.effectiveDueDate;
        if (cost == null || cost <= 0 || due == null) continue;
        final diff = calendarDaysBetween(today, due);
        if (diff < 0 || diff > filter.costWindowDays!) continue;
      }
      if (freeTokens.isNotEmpty) {
        final hay = searchableText(v);
        final ftsMatched = ftsIds != null && ftsIds.contains(v.id);
        final substringMatched = freeTokens.every(hay.contains);
        if (!ftsMatched && !substringMatched) continue;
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
          return (b.effectiveCost ?? 0).compareTo(a.effectiveCost ?? 0);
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

  double totalBudget(List<DocumentView> views, {bool activeOnly = true}) =>
      views
          .where(
            (v) =>
                v.doc.isDeleted == 0 &&
                (!activeOnly ||
                    (v.status != TrafficStatus.archived &&
                        v.status != TrafficStatus.done &&
                        v.status != TrafficStatus.ok)),
          )
          .fold<double>(0, (s, v) => s + (v.doc.estimatedCost ?? 0));
}
