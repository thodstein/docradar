import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../../data/models.dart';
import '../archive/asn_service.dart';
import '../calendar/workday_calculator.dart';
import '../database/app_database.dart';
import '../search/fuzzy_bm25_index.dart';
import 'ai_orchestrator.dart';
import 'ai_privacy_gate.dart';

class SmartInspectorDeadline {
  const SmartInspectorDeadline({
    required this.label,
    required this.kind,
    this.dateIso,
    this.workdays,
  });

  final String label;
  final String kind; // preclusive | procedural | control
  final String? dateIso;
  final int? workdays;

  Map<String, dynamic> toJson() => {
    'label': label,
    'kind': kind,
    if (dateIso != null) 'date_iso': dateIso,
    if (workdays != null) 'workdays': workdays,
  };
}

class RagCitation {
  const RagCitation({
    required this.documentId,
    required this.title,
    this.asnNumber,
    required this.pageNumber,
  });

  final String documentId;
  final String title;
  final int? asnNumber;
  final int pageNumber;

  String get chipLabel {
    final asn = asnNumber == null ? '' : '${AsnService.formatAsn(asnNumber!)}, ';
    return '$asnстр. $pageNumber · $title';
  }

  Map<String, dynamic> toJson() => {
    'doc_id': documentId,
    'title': title,
    if (asnNumber != null) 'asn': asnNumber,
    'page': pageNumber,
  };

  static List<RagCitation> parseList(String? jsonStr) {
    if (jsonStr == null || jsonStr.isEmpty) return const [];
    try {
      final raw = jsonDecode(jsonStr);
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            RagCitation(
              documentId: (item['doc_id'] ?? '').toString(),
              title: (item['title'] ?? '').toString(),
              asnNumber: (item['asn'] as num?)?.toInt(),
              pageNumber: (item['page'] as num?)?.toInt() ?? 1,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }
}

class VersionRiskItem {
  const VersionRiskItem({
    required this.severity,
    required this.category,
    required this.description,
  });

  final String severity; // high | medium | low
  final String category;
  final String description;
}

/// Applied AI workflows for DocRadar v2.0 §5.2:
/// - Smart Inspector (`ai_document_insights`)
/// - Persistent local RAG chat (`ai_rag_sessions` / `ai_rag_messages`)
/// - Motivated response / objection generator
/// - Semantic contract/version risk audit
class AiDocumentWorkflows {
  AiDocumentWorkflows({
    required this.db,
    required this.orchestrator,
    required this.privacyGate,
    this.calendar,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final AppDatabase db;
  final AiOrchestrator orchestrator;
  final AiPrivacyGate privacyGate;
  final WorkdayCalculator? calendar;
  final Uuid _uuid;

  Future<AiDocumentInsightRow?> loadInsight(String documentId) =>
      (db.select(db.aiDocumentInsights)
            ..where((t) => t.documentId.equals(documentId)))
          .getSingleOrNull();

  /// Extracts summary, procedural/preclusive deadlines (with RU workday math),
  /// violations/risks, and persists into `ai_document_insights`.
  Future<AiDocumentInsightRow> inspectDocument({
    required DocumentView view,
    required String ocrText,
    List<String> ancestorFolderIds = const [],
  }) async {
    final tier = await privacyGate.resolveTier(
      documentId: view.id,
      ancestorFolderIds: ancestorFolderIds,
    );
    final customTerms = await privacyGate.resolveCustomTerms(
      documentId: view.id,
      ancestorFolderIds: ancestorFolderIds,
    );

    const sys =
        'Ты «Умный инспектор» делопроизводства РФ. Извлеки данные из документа '
        'и верни СТРОГО валидный JSON без markdown: '
        '{"summary_ru":"...","deadlines":[{"label":"...","kind":"preclusive|procedural|control","date_iso":"YYYY-MM-DD|null","workdays":null}],"risks":[{"severity":"high|medium|low","clause":"...","description":"...","fine":"..."}]}';
    final user =
        'Документ: ${view.doc.title}\n'
        'Номер: ${view.doc.docNumber ?? "—"}\n'
        'Орган: ${view.doc.issuer ?? "—"}\n'
        'Текст OCR:\n${ocrText.length > 6000 ? ocrText.substring(0, 6000) : ocrText}';

    final resp = await orchestrator.complete(
      tier: tier,
      systemPrompt: sys,
      userPrompt: user,
      customRedactionTerms: customTerms,
      requireJson: true,
    );

    var summary = resp.text;
    var deadlines = <Map<String, dynamic>>[];
    var risks = <Map<String, dynamic>>[];
    try {
      final parsed = _extractJsonObject(resp.text);
      summary = (parsed['summary_ru'] ?? summary).toString();
      if (parsed['deadlines'] is List) {
        deadlines = [
          for (final item in (parsed['deadlines'] as List))
            if (item is Map)
              () {
                final m = item.cast<String, dynamic>();
                final wd = (m['workdays'] as num?)?.toInt();
                if ((m['date_iso'] == null ||
                        m['date_iso'].toString() == 'null') &&
                    wd != null &&
                    wd > 0 &&
                    calendar != null) {
                  final base = DateTime.now();
                  final computed = calendar!.addWorkdays(base, wd);
                  m['date_iso'] =
                      '${computed.year}-${computed.month.toString().padLeft(2, '0')}-${computed.day.toString().padLeft(2, '0')}';
                }
                return m;
              }(),
        ];
      }
      if (parsed['risks'] is List) {
        risks = [
          for (final item in (parsed['risks'] as List))
            if (item is Map) item.cast<String, dynamic>(),
        ];
      }
    } catch (_) {}

    final companion = AiDocumentInsightsCompanion.insert(
      documentId: view.id,
      summaryRu: summary,
      extractedDeadlinesJson: jsonEncode(deadlines),
      extractedRisksJson: jsonEncode(risks),
      suggestedFolderId: d.Value(view.doc.folderId),
      providerId: resp.providerId,
      createdAtUtc: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    await db
        .into(db.aiDocumentInsights)
        .insertOnConflictUpdate(companion);
    return (db.select(db.aiDocumentInsights)
          ..where((t) => t.documentId.equals(view.id)))
        .getSingle();
  }

  Future<List<AiRagSessionRow>> listRagSessions() =>
      (db.select(db.aiRagSessions)
            ..orderBy([(t) => d.OrderingTerm.desc(t.updatedAtUtc)]))
          .get();

  Future<List<AiRagMessageRow>> loadRagMessages(String sessionId) =>
      (db.select(db.aiRagMessages)
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => d.OrderingTerm.asc(t.createdAtUtc)]))
          .get();

  Future<void> deleteRagSession(String sessionId) async {
    await (db.delete(db.aiRagSessions)..where((t) => t.id.equals(sessionId)))
        .go();
  }

  /// Persistent multi-turn RAG chat backed by `FuzzyBm25Index` (with ASN +
  /// page citations) and enforcing the strictest `AiPrivacyTier` across hits.
  Future<({String sessionId, AiRagMessageRow assistantMessage, List<RagCitation> citations})>
  askRagChat({
    String? sessionId,
    required String question,
    required List<DocumentView> docs,
    required Future<String> Function(DocumentView view) readOcr,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final sid = (sessionId == null || sessionId.isEmpty)
        ? _uuid.v4()
        : sessionId;
    final existing =
        await (db.select(db.aiRagSessions)..where((t) => t.id.equals(sid)))
            .getSingleOrNull();
    if (existing == null) {
      final title = question.trim().length > 60
          ? '${question.trim().substring(0, 60)}…'
          : question.trim();
      await db.into(db.aiRagSessions).insert(
        AiRagSessionsCompanion.insert(
          id: sid,
          title: title.isEmpty ? 'Новый чат по архиву' : title,
          createdAtUtc: nowMs,
          updatedAtUtc: nowMs,
        ),
      );
    }

    await db.into(db.aiRagMessages).insert(
      AiRagMessagesCompanion.insert(
        id: _uuid.v4(),
        sessionId: sid,
        senderRole: 'user',
        contentText: question.trim(),
        createdAtUtc: nowMs,
      ),
    );

    final searchDocs = <FuzzySearchDocument>[];
    final byId = <String, DocumentView>{};
    for (final v in docs.take(80)) {
      byId[v.id] = v;
      final ocr = await readOcr(v);
      final pages = ocr.contains('\f')
          ? ocr.split('\f')
          : [ocr];
      searchDocs.add(
        FuzzySearchDocument(
          id: v.id,
          title: v.doc.title,
          asnNumber: v.doc.asnNumber,
          metadata:
              '${v.doc.docNumber ?? ''} ${v.doc.issuer ?? ''} ${v.doc.category ?? ''}',
          pages: pages,
        ),
      );
    }

    final index = FuzzyBm25Index.build(searchDocs);
    final hits = index.search(question, limit: 6);
    var strictestTier = AiPrivacyTier.openCloudAllowed;
    final customTerms = <String>{};
    for (final h in hits) {
      final t = await privacyGate.resolveTier(documentId: h.documentId);
      strictestTier = AiPrivacyTier.strictest(strictestTier, t);
      customTerms.addAll(
        await privacyGate.resolveCustomTerms(documentId: h.documentId),
      );
    }
    if (hits.isEmpty) {
      strictestTier = AiPrivacyTier.airgappedLocalOnly;
    }

    final ctx = hits
        .map(
          (h) =>
              '[DOC:${h.documentId}][ASN:${h.asnNumber ?? '—'}][PAGE:${h.pageNumber}] ${h.title}\n${h.snippet}',
        )
        .join('\n\n---\n\n');

    final resp = await orchestrator.complete(
      tier: strictestTier,
      systemPrompt:
          'Ты локальный RAG-аналитик архива DocRadar. Отвечай строго на русском '
          'языке только по предоставленным фрагментам документов. Обязательно '
          'указывай ссылки на ASN и номер страницы, если они есть. Верни JSON: '
          '{"answer":"...","cited":[{"doc_id":"...","page":1}]}',
      userPrompt: 'Фрагменты:\n$ctx\n\nВопрос: $question',
      customRedactionTerms: customTerms.toList(),
      requireJson: true,
    );

    var answerText = resp.text;
    final citations = <RagCitation>[];
    final validHitIds = hits.map((h) => h.documentId).toSet();
    try {
      final parsed = _extractJsonObject(resp.text);
      answerText = (parsed['answer'] ?? answerText).toString();
      if (parsed['cited'] is List) {
        for (final item in (parsed['cited'] as List)) {
          if (item is Map) {
            final did = (item['doc_id'] ?? '').toString();
            final pg = (item['page'] as num?)?.toInt() ?? 1;
            if (validHitIds.contains(did) && byId.containsKey(did)) {
              citations.add(
                RagCitation(
                  documentId: did,
                  title: byId[did]!.doc.title,
                  asnNumber: byId[did]!.doc.asnNumber,
                  pageNumber: pg,
                ),
              );
            }
          }
        }
      }
    } catch (_) {}

    if (citations.isEmpty) {
      for (final h in hits.take(3)) {
        citations.add(
          RagCitation(
            documentId: h.documentId,
            title: h.title,
            asnNumber: h.asnNumber,
            pageNumber: h.pageNumber,
          ),
        );
      }
    }

    final ansMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final ansId = _uuid.v4();
    await db.into(db.aiRagMessages).insert(
      AiRagMessagesCompanion.insert(
        id: ansId,
        sessionId: sid,
        senderRole: 'assistant',
        contentText: answerText,
        citedDocPagesJson: d.Value(
          jsonEncode([for (final c in citations) c.toJson()]),
        ),
        createdAtUtc: ansMs,
      ),
    );
    await (db.update(db.aiRagSessions)..where((t) => t.id.equals(sid))).write(
      AiRagSessionsCompanion(updatedAtUtc: d.Value(ansMs)),
    );
    final ansRow =
        await (db.select(db.aiRagMessages)..where((t) => t.id.equals(ansId)))
            .getSingle();
    return (sessionId: sid, assistantMessage: ansRow, citations: citations);
  }

  /// Generates a formal Russian motivated objection / compliance reply.
  Future<String> draftMotivatedResponse({
    required DocumentView target,
    required String targetOcr,
    List<({String title, String snippet})> precedents = const [],
    List<String> ancestorFolderIds = const [],
  }) async {
    final tier = await privacyGate.resolveTier(
      documentId: target.id,
      ancestorFolderIds: ancestorFolderIds,
    );
    final customTerms = await privacyGate.resolveCustomTerms(
      documentId: target.id,
      ancestorFolderIds: ancestorFolderIds,
    );
    final precText = precedents
        .take(4)
        .map((p) => '- ${p.title}: ${p.snippet}')
        .join('\n');
    final resp = await orchestrator.complete(
      tier: tier,
      systemPrompt:
          'Ты юрист-делопроизводитель РФ. Составь структурированный проект '
          'мотивированного ответа/возражения в строгом деловом стиле на русском языке.',
      userPrompt:
          'Входящий документ: ${target.doc.title} №${target.doc.docNumber ?? 'б/н'} от ${target.doc.issuer ?? '—'}\n'
          'Содержание:\n${targetOcr.length > 4500 ? targetOcr.substring(0, 4500) : targetOcr}\n'
          '${precText.isEmpty ? '' : '\nРелевантные прецеденты из архива:\n$precText'}',
      customRedactionTerms: customTerms,
    );
    return resp.text;
  }

  /// Semantic audit comparing two contract/regulation versions for hidden risks.
  Future<List<VersionRiskItem>> auditVersionRisks({
    required String oldTitle,
    required String oldOcr,
    required String newTitle,
    required String newOcr,
    required AiPrivacyTier tier,
    List<String> customRedactionTerms = const [],
  }) async {
    final resp = await orchestrator.complete(
      tier: tier,
      systemPrompt:
          'Сравни две редакции документа и выяви скрытые риски: смещение сроков '
          'оплаты, изменение пределов ответственности, односторонние штрафы. '
          'Верни СТРОГО JSON: {"risks":[{"severity":"high|medium|low","category":"...","description":"..."}]}',
      userPrompt:
          'СТАРАЯ ВЕРСИЯ ($oldTitle):\n${oldOcr.length > 3500 ? oldOcr.substring(0, 3500) : oldOcr}\n\n'
          'НОВАЯ ВЕРСИЯ ($newTitle):\n${newOcr.length > 3500 ? newOcr.substring(0, 3500) : newOcr}',
      customRedactionTerms: customRedactionTerms,
      requireJson: true,
    );
    final parsed = _extractJsonObject(resp.text);
    final rawList = (parsed['risks'] as List? ?? const []);
    return [
      for (final item in rawList)
        if (item is Map)
          VersionRiskItem(
            severity: (item['severity'] ?? 'medium').toString(),
            category: (item['category'] ?? 'Риск').toString(),
            description: (item['description'] ?? '').toString(),
          ),
    ];
  }

  static Map<String, dynamic> _extractJsonObject(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start == -1 || end <= start) {
      throw const FormatException('No JSON object found in AI response.');
    }
    return (jsonDecode(raw.substring(start, end + 1)) as Map)
        .cast<String, dynamic>();
  }
}
