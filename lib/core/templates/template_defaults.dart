import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class CardTemplate {
  const CardTemplate({
    required this.id,
    required this.name,
    required this.icon,
    required this.docType,
    required this.category,
    required this.titleHint,
    this.fields = const [],
    this.defaultLeadTimeDays = 0,
    this.defaultBufferDays = const [60, 30, 7, 1],
    this.estimatedCost,
    this.recurrenceRule,
    this.keyword = '',
  });

  final String id;
  final String name;
  final String icon;
  final String docType;
  final String category;
  final String titleHint;
  final List<String> fields;
  final int defaultLeadTimeDays;
  final List<int> defaultBufferDays;
  final double? estimatedCost;
  final String? recurrenceRule;
  final String keyword;

  factory CardTemplate.fromJson(Map<String, dynamic> json) => CardTemplate(
        id: json['id'].toString(),
        name: json['name'].toString(),
        icon: (json['icon'] ?? 'description').toString(),
        docType: (json['doc_type'] ?? 'standard').toString(),
        category: (json['category'] ?? 'Прочее').toString(),
        titleHint: (json['title_hint'] ?? '').toString(),
        fields: ((json['fields'] as List?) ?? const []).map((e) => e.toString()).toList(),
        defaultLeadTimeDays: (json['default_lead_time_days'] as num?)?.toInt() ?? 0,
        defaultBufferDays: ((json['default_buffer_days'] as List?) ?? const [60, 30, 7, 1])
            .map((e) => (e as num).toInt())
            .toList(),
        estimatedCost: (json['estimated_cost'] as num?)?.toDouble(),
        recurrenceRule: json['recurrence_rule']?.toString(),
        keyword: (json['keyword'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'doc_type': docType,
        'category': category,
        'title_hint': titleHint,
        'fields': fields,
        'default_lead_time_days': defaultLeadTimeDays,
        'default_buffer_days': defaultBufferDays,
        'estimated_cost': estimatedCost,
        if (recurrenceRule != null) 'recurrence_rule': recurrenceRule,
        'keyword': keyword,
      };
}

/// 12 bundled card templates + user templates stored in `saved_presets`.
class DefaultTemplates {
  static List<CardTemplate>? _cache;

  static List<CardTemplate> get fallback => const [
        CardTemplate(id: 'tpl_passport', name: 'Паспорт РФ', icon: 'badge', docType: 'standard', category: 'Личные документы', titleHint: 'Паспорт гражданина РФ', defaultLeadTimeDays: 30, defaultBufferDays: [180, 90, 30, 7]),
        CardTemplate(id: 'tpl_intl_passport', name: 'Загранпаспорт', icon: 'flight', docType: 'standard', category: 'Личные документы', titleHint: 'Заграничный паспорт', defaultLeadTimeDays: 90, defaultBufferDays: [180, 120, 60, 14]),
        CardTemplate(id: 'tpl_driver', name: 'Водительское удостоверение', icon: 'directions_car', docType: 'standard', category: 'Авто', titleHint: 'Водительское удостоверение', defaultLeadTimeDays: 30, defaultBufferDays: [180, 90, 30, 7]),
        CardTemplate(id: 'tpl_osago', name: 'ОСАГО / КАСКО', icon: 'shield', docType: 'standard', category: 'Авто', titleHint: 'Полис ОСАГО', defaultLeadTimeDays: 14, defaultBufferDays: [30, 14, 7, 1], estimatedCost: 7500),
        CardTemplate(id: 'tpl_attestation', name: 'Удостоверение / Аттестация', icon: 'workspace_premium', docType: 'standard', category: 'Аттестации', titleHint: 'Удостоверение по охране труда', defaultLeadTimeDays: 30, defaultBufferDays: [60, 30, 14, 3], estimatedCost: 4500),
        CardTemplate(id: 'tpl_prescription', name: 'Предписание', icon: 'gavel', docType: 'prescription', category: 'Предписания', titleHint: 'Предписание об устранении нарушений', defaultBufferDays: [14, 7, 3, 1]),
        CardTemplate(id: 'tpl_letter', name: 'Входящее письмо', icon: 'mail', docType: 'correspondence', category: 'Корреспонденция', titleHint: 'Запрос о предоставлении документов', defaultBufferDays: [5, 3, 2, 1]),
        CardTemplate(id: 'tpl_contract', name: 'Договор', icon: 'description', docType: 'standard', category: 'Договоры', titleHint: 'Договор оказания услуг', defaultLeadTimeDays: 30, defaultBufferDays: [90, 60, 30, 7]),
        CardTemplate(id: 'tpl_poa', name: 'Доверенность', icon: 'handshake', docType: 'standard', category: 'Личные документы', titleHint: 'Доверенность', defaultLeadTimeDays: 14, defaultBufferDays: [30, 14, 7, 1]),
        CardTemplate(id: 'tpl_warranty', name: 'Гарантия / Чек', icon: 'receipt_long', docType: 'standard', category: 'Гарантии', titleHint: 'Гарантийный талон', defaultBufferDays: [30, 14, 7, 1]),
        CardTemplate(id: 'tpl_verification', name: 'Поверка / ТО', icon: 'speed', docType: 'recurring', category: 'Поверки и ТО', titleHint: 'Поверка прибора учёта', defaultLeadTimeDays: 14, defaultBufferDays: [60, 30, 14, 3], estimatedCost: 2500, recurrenceRule: 'FREQ=YEARLY;INTERVAL=1'),
        CardTemplate(id: 'tpl_medical', name: 'Медсправка', icon: 'medical_services', docType: 'standard', category: 'Медицина', titleHint: 'Медицинская справка', defaultLeadTimeDays: 14, defaultBufferDays: [60, 30, 14, 3], estimatedCost: 3000),
      ];

  static Future<List<CardTemplate>> load() async {
    if (_cache != null) return _cache!;
    try {
      final raw = await rootBundle.loadString('assets/templates/default_templates.json');
      final list = (jsonDecode(raw) as List)
          .map((e) => CardTemplate.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      _cache = list;
      return list;
    } catch (_) {
      _cache = fallback;
      return fallback;
    }
  }
}
