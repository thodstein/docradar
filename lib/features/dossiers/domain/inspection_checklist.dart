import '../../../core/calendar/traffic_light_evaluator.dart';
import '../../../data/models.dart';

/// One required document entry inside an [InspectionChecklist].
class InspectionChecklistItem {
  const InspectionChecklistItem({
    required this.title,
    this.keywords = const [],
    this.requiredDocType,
    this.requireNotOverdue = true,
  });

  final String title;
  final List<String> keywords;
  final String? requiredDocType;
  final bool requireNotOverdue;

  Map<String, dynamic> toJson() => {
    'title': title,
    if (keywords.isNotEmpty) 'keywords': keywords,
    if (requiredDocType != null && requiredDocType!.isNotEmpty)
      'required_doc_type': requiredDocType,
    'require_not_overdue': requireNotOverdue,
  };

  factory InspectionChecklistItem.fromJson(Map<String, dynamic> json) =>
      InspectionChecklistItem(
        title: (json['title'] ?? '').toString().trim(),
        keywords: [
          for (final k in (json['keywords'] as List? ?? const []))
            if (k.toString().trim().isNotEmpty) k.toString().trim(),
        ],
        requiredDocType: json['required_doc_type']?.toString(),
        requireNotOverdue: json['require_not_overdue'] != false,
      );
}

enum ChecklistItemStatus { ok, overdue, missing }

class ChecklistItemEvaluation {
  const ChecklistItemEvaluation({
    required this.item,
    required this.status,
    this.matchedDoc,
  });

  final InspectionChecklistItem item;
  final ChecklistItemStatus status;
  final DocumentView? matchedDoc;
}

class ChecklistEvaluation {
  const ChecklistEvaluation({
    required this.checklist,
    required this.items,
  });

  final InspectionChecklist checklist;
  final List<ChecklistItemEvaluation> items;

  int get totalCount => items.length;
  int get okCount =>
      items.where((i) => i.status == ChecklistItemStatus.ok).length;
  int get overdueCount =>
      items.where((i) => i.status == ChecklistItemStatus.overdue).length;
  int get missingCount =>
      items.where((i) => i.status == ChecklistItemStatus.missing).length;
  int get readinessPercent =>
      totalCount == 0 ? 0 : ((okCount * 100) / totalCount).round();
  List<String> get matchedDocumentIds => [
    for (final i in items)
      if (i.matchedDoc != null) i.matchedDoc!.id,
  ].toSet().toList();
}

/// Reusable inspection readiness checklist (4 built-in Russian templates +
/// custom user checklists persisted in `saved_presets`).
class InspectionChecklist {
  const InspectionChecklist({
    required this.id,
    required this.name,
    this.description = '',
    required this.items,
    this.isBuiltIn = false,
  });

  final String id;
  final String name;
  final String description;
  final List<InspectionChecklistItem> items;
  final bool isBuiltIn;

  static const presetType = 'inspection_checklist';

  ChecklistEvaluation evaluate(List<DocumentView> docs) {
    final active = docs.where((d) => d.doc.isDeleted == 0).toList();
    final results = <ChecklistItemEvaluation>[];
    for (final item in items) {
      DocumentView? best;
      var bestScore = 0;
      for (final v in active) {
        if (item.requiredDocType != null &&
            item.requiredDocType!.isNotEmpty &&
            v.doc.docType != item.requiredDocType) {
          continue;
        }
        final hay = [
          v.doc.title,
          v.doc.category ?? '',
          v.doc.issuer ?? '',
          v.doc.docNumber ?? '',
          v.tags.map((t) => t.name).join(' '),
        ].join(' ').toLowerCase().replaceAll('ё', 'е');
        var score = 0;
        for (final kw in item.keywords) {
          final norm = kw.toLowerCase().replaceAll('ё', 'е').trim();
          if (norm.isNotEmpty && hay.contains(norm)) score++;
        }
        if (item.keywords.isEmpty &&
            item.requiredDocType != null &&
            v.doc.docType == item.requiredDocType) {
          score = 1;
        }
        if (score > bestScore) {
          bestScore = score;
          best = v;
        }
      }
      if (best == null) {
        results.add(
          ChecklistItemEvaluation(
            item: item,
            status: ChecklistItemStatus.missing,
          ),
        );
      } else if (item.requireNotOverdue &&
          best.status == TrafficStatus.overdue) {
        results.add(
          ChecklistItemEvaluation(
            item: item,
            status: ChecklistItemStatus.overdue,
            matchedDoc: best,
          ),
        );
      } else {
        results.add(
          ChecklistItemEvaluation(
            item: item,
            status: ChecklistItemStatus.ok,
            matchedDoc: best,
          ),
        );
      }
    }
    return ChecklistEvaluation(checklist: this, items: results);
  }

  Map<String, dynamic> toJson() => {
    'description': description,
    'items': [for (final i in items) i.toJson()],
  };

  factory InspectionChecklist.fromPreset({
    required String id,
    required String name,
    required Map<String, dynamic> config,
  }) => InspectionChecklist(
    id: id,
    name: name,
    description: (config['description'] ?? '').toString(),
    items: [
      for (final raw in (config['items'] as List? ?? const []))
        if (raw is Map)
          InspectionChecklistItem.fromJson(raw.cast<String, dynamic>()),
    ],
  );

  static const List<InspectionChecklist> builtIn = [
    InspectionChecklist(
      id: 'builtin_fire_mchs',
      name: 'Проверка МЧС (ПБ)',
      description: 'Базовый комплект документов к проверке пожарного надзора',
      isBuiltIn: true,
      items: [
        InspectionChecklistItem(
          title: 'Приказ о назначении ответственного за ПБ',
          keywords: ['приказ', 'ответственн', 'пб', 'пожарн'],
        ),
        InspectionChecklistItem(
          title: 'Декларация пожарной безопасности',
          keywords: ['деклараци', 'пожарн'],
        ),
        InspectionChecklistItem(
          title: 'Договор/акт ТО АПС и СОУЭ',
          keywords: ['апс', 'соуэ', 'пожарн', 'сигнализац'],
        ),
        InspectionChecklistItem(
          title: 'Удостоверения ПТМ / инструктажи',
          keywords: ['птм', 'инструктаж', 'обучен'],
        ),
        InspectionChecklistItem(
          title: 'Предписания и отчёты об устранении',
          keywords: ['предписан', 'мчс', 'устранен'],
        ),
      ],
    ),
    InspectionChecklist(
      id: 'builtin_tender',
      name: 'Тендерный пакет',
      description: 'Обязательные документы для участия в закупках',
      isBuiltIn: true,
      items: [
        InspectionChecklistItem(
          title: 'Выписка ЕГРЮЛ / учредительные документы',
          keywords: ['егрюл', 'устав', 'учредитель'],
        ),
        InspectionChecklistItem(
          title: 'Справка ФНС об отсутствии задолженности',
          keywords: ['фнс', 'ифнс', 'задолжен', 'налог'],
        ),
        InspectionChecklistItem(
          title: 'Доверенность подписанта',
          keywords: ['доверенност', 'полномоч'],
        ),
        InspectionChecklistItem(
          title: 'Опыт / исполненные договоры и акты',
          keywords: ['договор', 'акт'],
        ),
      ],
    ),
    InspectionChecklist(
      id: 'builtin_car',
      name: 'Автомобиль',
      description: 'Полисы, регистрационные и технические документы ТС',
      isBuiltIn: true,
      items: [
        InspectionChecklistItem(
          title: 'СТС / ПТС',
          keywords: ['стс', 'птс', 'транспортн'],
        ),
        InspectionChecklistItem(
          title: 'Полис ОСАГО / КАСКО',
          keywords: ['осаго', 'каско', 'полис'],
        ),
        InspectionChecklistItem(
          title: 'Диагностическая карта / ТО',
          keywords: ['техосмотр', 'диагностическ', 'поверк'],
        ),
      ],
    ),
    InspectionChecklist(
      id: 'builtin_realestate',
      name: 'Сделка с недвижимостью',
      description: 'Пакет проверки и оформления объекта недвижимости',
      isBuiltIn: true,
      items: [
        InspectionChecklistItem(
          title: 'Выписка ЕГРН',
          keywords: ['егрн', 'росреестр', 'выписка'],
        ),
        InspectionChecklistItem(
          title: 'Договор купли-продажи / аренды',
          keywords: ['договор', 'аренд', 'купл'],
        ),
        InspectionChecklistItem(
          title: 'Акт приёма-передачи',
          keywords: ['акт', 'прием', 'передач'],
        ),
      ],
    ),
  ];
}
