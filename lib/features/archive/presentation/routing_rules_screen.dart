import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../core/ai/ai_orchestrator.dart';
import '../../../core/archive/auto_router/ai_document_router.dart';
import '../../../core/database/app_database.dart';
import '../../../ui/widgets/common.dart';
import '../domain/routing_decision.dart';
import 'dry_run_sort_dialog.dart';
import 'folder_sets_dialog.dart';
import 'semantic_grouping_dialog.dart';
import 'widgets/folder_tree_widget.dart';

Future<void> showImportPresetsDialog(BuildContext context) async {
  final controller = AppScope.read(context);
  List<(String, String, bool)> presets;
  try {
    final raw = await controller.routingRepo.availablePresetNames();
    presets = [
      for (final line in raw)
        if (line.contains('|'))
          (line.split('|').first, line.substring(line.indexOf('|') + 1), true)
        else
          (line, line, true),
    ];
  } catch (e) {
    if (context.mounted)
      showSnack(context, 'Не удалось загрузить пресеты: $e', error: true);
    return;
  }
  if (!context.mounted) return;
  final result = await showDialog<List<String>>(
    context: context,
    builder: (ctx) => _PresetsDialog(initial: presets),
  );
  if (result == null || !context.mounted) return;
  try {
    final imported = await controller.importArchivePresets(presetIds: result);
    if (imported != null && context.mounted) {
      showSnack(context, imported.summary);
    }
  } catch (e) {
    if (context.mounted)
      showSnack(context, 'Ошибка импорта пресетов: $e', error: true);
  }
}

class _PresetsDialog extends StatefulWidget {
  const _PresetsDialog({required this.initial});
  final List<(String, String, bool)> initial;

  @override
  State<_PresetsDialog> createState() => _PresetsDialogState();
}

class _PresetsDialogState extends State<_PresetsDialog> {
  late List<(String, String, bool)> _items;

  @override
  void initState() {
    super.initState();
    _items = [...widget.initial];
  }

  @override
  Widget build(BuildContext context) {
    final selected = _items.where((e) => e.$3).map((e) => e.$1).toList();
    return AlertDialog(
      title: const Text('Пресеты категорий и правил'),
      content: SizedBox(
        width: 460,
        child: ListView(
          shrinkWrap: true,
          children: [
            const Text(
              'Встроенные офлайн-наборы папок, ключевых слов и правил. Повторный импорт не дублирует папки и правила.',
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _items.length; i++)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _items[i].$3,
                title: Text(_items[i].$2),
                subtitle: Text(_items[i].$1),
                onChanged: (v) => setState(() {
                  final item = _items[i];
                  _items[i] = (item.$1, item.$2, v ?? false);
                }),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: selected.isEmpty
              ? null
              : () => Navigator.pop(context, selected),
          child: Text('Подключить (${selected.length})'),
        ),
      ],
    );
  }
}

class RoutingRulesScreen extends StatelessWidget {
  const RoutingRulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final rules = controller.routingRules;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        PageHeader(
          title: 'Автосортировка и правила',
          subtitle: 'Уровень 1 — жёсткие правила; Уровень 2 — веса ключевых слов; Уровень 3 — локальное обучение TF-IDF; Уровень 4 — ИИ (опционально)',
          actions: const [],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => showDryRunSortDialog(context),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: const Text('Предпросмотр (Dry Run)'),
            ),
            FilledButton.tonalIcon(
              key: const Key('routing-folder-sets-btn'),
              onPressed: () => showFolderSetsDialog(context),
              icon: const Icon(Icons.create_new_folder_outlined, size: 17),
              label: Text(
                controller.folderSets.isEmpty
                    ? 'Сеты папок'
                    : 'Сеты папок (${controller.folderSets.length})',
              ),
            ),
            FilledButton.tonalIcon(
              key: const Key('routing-semantic-group-btn'),
              onPressed: () => showSemanticGroupingDialog(context),
              icon: const Icon(Icons.hub_outlined, size: 17),
              label: const Text('По смыслу'),
            ),
            OutlinedButton.icon(
              key: const Key('routing-rebuild-classifier-btn'),
              onPressed: () async {
                final stats = await controller.rebuildRoutingClassifier();
                if (context.mounted) {
                  showSnack(
                    context,
                    'Классификатор переобучен: ${stats.documents} док., ${stats.folders} папок, ${stats.terms} терминов.',
                  );
                }
              },
              icon: const Icon(Icons.model_training_rounded, size: 17),
              label: const Text('Переобучить по архиву'),
            ),
            OutlinedButton.icon(
              onPressed: () => showImportPresetsDialog(context),
              icon: const Icon(Icons.category_outlined, size: 17),
              label: const Text('Подключить пресеты'),
            ),
            FilledButton.icon(
              onPressed: () => _editRule(context, controller, null),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Новое правило'),
            ),
            OutlinedButton.icon(
              onPressed: controller.lastRoutingBatchId == null
                  ? null
                  : () async {
                      await controller.undoRoutingBatch(
                        controller.lastRoutingBatchId!,
                      );
                      if (context.mounted) {
                        showSnack(context, 'Последняя сортировка отменена.');
                      }
                    },
              icon: const Icon(Icons.undo_rounded, size: 17),
              label: const Text('Отменить последнюю'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const _AiRoutingCard(),
        const SizedBox(height: 12),
        if (rules.isEmpty)
          EmptyState(
            icon: Icons.rule_folder_outlined,
            title: 'Правил пока нет',
            message: 'Подключите готовые пресеты (ПБ, ТБ, ГО и ЧС, Договоры, Личное) или создайте своё правило с шаблоном пути {year}, {issuer}, {owner}.',
            action: FilledButton.icon(
              onPressed: () => showImportPresetsDialog(context),
              icon: const Icon(Icons.category_outlined, size: 17),
              label: const Text('Подключить пресеты'),
            ),
          )
        else
          for (final rule in rules)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              color: theme.colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.5,
                  ),
                ),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Text(
                    '${rule.priority}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                title: Text(
                  rule.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      'Условия: ${_conditionsSummary(rule)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      rule.targetPathTemplate != null &&
                              rule.targetPathTemplate!.isNotEmpty
                          ? 'Шаблон пути: ${rule.targetPathTemplate}'
                          : 'Папка: ${controller.archiveFolderPath(rule.targetFolderId) ?? 'не задана'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    if (rule.actions.isNotEmpty)
                      Text(
                        'Действия: ${_actionsSummary(rule.actions)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: rule.isEnabled,
                      onChanged: controller.busy
                          ? null
                          : (v) async {
                              await controller.routingRepo.setRuleEnabled(
                                rule.id,
                                v,
                              );
                              await controller.refresh();
                            },
                    ),
                    IconButton(
                      tooltip: 'Изменить правило',
                      onPressed: () => _editRule(context, controller, rule),
                      icon: const Icon(Icons.edit_outlined, size: 19),
                    ),
                    IconButton(
                      tooltip: 'Удалить правило',
                      onPressed: controller.busy
                          ? null
                          : () async {
                              await controller.routingRepo.deleteRule(rule.id);
                              await controller.refresh();
                            },
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 10),
        const _AiOrchestratorCard(),
        const SizedBox(height: 10),
        Text(
          'Пороги: ≥ ${(controller.settings.routingHighThreshold * 100).round()}% — автоперенос в папку (с меткой «Авто» и возможностью отката пачки); ${(controller.settings.routingMediumThreshold * 100).round()}%–${(controller.settings.routingHighThreshold * 100).round() - 1}% — предложение принять в один клик; ниже — документ остаётся в Inbox.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  static String _conditionsSummary(RoutingRuleSpec rule) {
    final raw = rule.conditions['rules'];
    if (raw is List && raw.isNotEmpty) {
      return raw
          .whereType<Map>()
          .map((r) {
            final field = r['field'] ?? 'field';
            final op = r['operator'] ?? 'contains';
            final value = r['value'] ?? '';
            return '$field $op "$value"';
          })
          .take(3)
          .join(' ${rule.conditions['op'] ?? 'OR'} ');
    }
    return jsonEncode(rule.conditions);
  }

  static String _actionsSummary(Map<String, dynamic> actions) {
    final out = <String>[];
    if (actions['doc_type'] != null) out.add('тип ${actions['doc_type']}');
    if (actions['category'] is String &&
        (actions['category'] as String).trim().isNotEmpty) {
      out.add('категория ${actions['category']}');
    }
    if (actions['tags'] is List && (actions['tags'] as List).isNotEmpty) {
      out.add('теги ${(actions['tags'] as List).join(', ')}');
    }
    if (actions['buffer_days'] is List &&
        (actions['buffer_days'] as List).isNotEmpty) {
      out.add('буфер ${(actions['buffer_days'] as List).join('/')}');
    }
    if (actions['retention_years'] != null) {
      out.add('хранение ${actions['retention_years']} г.');
    }
    if (actions['is_archived'] is bool) {
      out.add((actions['is_archived'] as bool) ? 'в архив' : 'на радар');
    }
    return out.isEmpty ? jsonEncode(actions) : out.join(' · ');
  }

  Future<void> _editRule(
    BuildContext context,
    AppController controller,
    RoutingRuleSpec? existing,
  ) async {
    final result = await showDialog<_RuleFormResult>(
      context: context,
      builder: (_) => _RuleDialog(controller: controller, existing: existing),
    );
    if (result == null || !context.mounted) return;
    try {
      await controller.routingRepo.saveRule(
        id: existing?.id,
        workspaceId: existing?.workspaceId,
        name: result.name,
        priority: result.priority,
        conditions: result.conditions,
        targetFolderId: result.targetFolderId,
        targetPathTemplate: result.targetPathTemplate,
        actions: result.actions,
        minConfidence: result.minConfidence,
        isEnabled: existing?.isEnabled ?? true,
      );
      await controller.refresh();
      if (context.mounted) showSnack(context, 'Правило сохранено.');
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось сохранить правило: $e', error: true);
    }
  }
}

class _RuleFormResult {
  const _RuleFormResult({
    required this.name,
    required this.priority,
    required this.conditions,
    required this.targetFolderId,
    required this.targetPathTemplate,
    required this.actions,
    required this.minConfidence,
  });
  final String name;
  final int priority;
  final Map<String, dynamic> conditions;
  final String? targetFolderId;
  final String targetPathTemplate;
  final Map<String, dynamic> actions;
  final double minConfidence;
}

class _ConditionRow {
  _ConditionRow({
    String field = 'issuer',
    String operator = 'contains',
    String value = '',
  }) : field = field,
       operator = operator,
       value = TextEditingController(text: value);

  String field;
  String operator;
  final TextEditingController value;

  void dispose() => value.dispose();
}

const _ruleFields = {
  'issuer': 'Отправитель / ведомство',
  'owner_name': 'Владелец / ответственный',
  'category': 'Категория',
  'ocr_text': 'OCR-текст',
  'title': 'Название',
  'doc_number': 'Номер документа',
  'original_filename': 'Имя файла',
  'tags': 'Теги',
  'doc_type': 'Тип документа',
  'estimated_cost': 'Оценка стоимости',
  'currency': 'Валюта',
  'ocr_quality': 'Качество OCR (%)',
  'ocr_status': 'Статус OCR',
  'issue_date': 'Дата документа',
  'due_date': 'Срок / дедлайн',
  'is_archived': 'В архиве',
  'is_inbox': 'В Inbox',
  'physical_location': 'Место хранения',
  'inventory_code': 'Инвентарный код',
};

const _ruleOperators = {
  'contains': 'содержит',
  'equals': 'равно',
  'regex': 'regex',
  'not_contains': 'не содержит',
  'starts_with': 'начинается с',
  'ends_with': 'заканчивается на',
  'has_tag': 'есть тег',
  'not_has_tag': 'нет тега',
  'in_list': 'входит в список',
  'not_in_list': 'не входит в список',
  'gt': 'больше',
  'gte': 'больше или равно',
  'lt': 'меньше',
  'lte': 'меньше или равно',
  'before': 'раньше даты',
  'after': 'позже даты',
  'on': 'в дату',
  'within_days': 'в пределах N дней',
  'overdue': 'просрочено',
  'not_empty': 'заполнено',
  'empty': 'пусто',
};

const _noValueOperators = {'not_empty', 'empty', 'overdue'};

class _RuleDialog extends StatefulWidget {
  const _RuleDialog({required this.controller, this.existing});
  final AppController controller;
  final RoutingRuleSpec? existing;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late final TextEditingController _name;
  late final TextEditingController _priority;
  late final TextEditingController _template;
  late final TextEditingController _tags;
  late final TextEditingController _actionCategory;
  late final TextEditingController _buffer;
  late final TextEditingController _retention;
  bool _isArchived = false;
  late double _minConfidence;
  late String _logic;
  late List<_ConditionRow> _conditions;
  String? _targetFolderId;
  String _docType = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _name = TextEditingController(text: r?.name ?? '');
    _priority = TextEditingController(text: '${r?.priority ?? 100}');
    _template = TextEditingController(text: r?.targetPathTemplate ?? '');
    _targetFolderId = r?.targetFolderId;
    final conditions = r?.conditions ?? const <String, dynamic>{};
    _logic = (conditions['op'] ?? 'OR').toString().toUpperCase() == 'AND'
        ? 'AND'
        : 'OR';
    _conditions = [];
    final rawRules = conditions['rules'];
    if (rawRules is List && rawRules.isNotEmpty) {
      for (final raw in rawRules) {
        if (raw is! Map) continue;
        _conditions.add(
          _ConditionRow(
            field: (raw['field'] ?? 'issuer').toString(),
            operator: (raw['operator'] ?? 'contains').toString(),
            value: (raw['value'] ?? '').toString(),
          ),
        );
      }
    } else if (conditions['field'] != null) {
      _conditions.add(
        _ConditionRow(
          field: (conditions['field'] ?? 'issuer').toString(),
          operator: (conditions['operator'] ?? 'contains').toString(),
          value: (conditions['value'] ?? '').toString(),
        ),
      );
    }
    if (_conditions.isEmpty) _conditions.add(_ConditionRow());
    final actions = r?.actions ?? const <String, dynamic>{};
    _docType = (actions['doc_type'] ?? '').toString();
    _actionCategory = TextEditingController(
      text: (actions['category'] ?? '').toString(),
    );
    final tags = actions['tags'];
    _tags = TextEditingController(text: tags is List ? tags.join(', ') : '');
    final buffer = actions['buffer_days'];
    _buffer = TextEditingController(
      text: buffer is List ? buffer.join(', ') : '',
    );
    _retention = TextEditingController(
      text: actions['retention_years']?.toString() ?? '',
    );
    _isArchived = actions['is_archived'] == true;
    final rawMin = r?.minConfidence ?? 0.80;
    _minConfidence = rawMin.clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _priority,
      _template,
      _tags,
      _actionCategory,
      _buffer,
      _retention,
    ]) {
      c.dispose();
    }
    for (final c in _conditions) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTargetFolder() async {
    final controller = widget.controller;
    final picked = await showArchiveFolderPicker(
      context,
      controller.archiveFolders,
      selectedId: _targetFolderId,
      workspaceId:
          widget.existing?.workspaceId ??
          controller.visibleWorkspaces.firstOrNull?.id,
      title: 'Целевая папка правила',
    );
    if (picked == null || !mounted) return;
    setState(() => _targetFolderId = picked == '__root__' ? null : picked);
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Укажите название правила.');
      return;
    }
    final rules = <Map<String, String>>[];
    for (final row in _conditions) {
      final value = row.value.text.trim();
      final noValue = _noValueOperators.contains(row.operator);
      if (value.isEmpty && !noValue) continue;
      rules.add({
        'field': row.field,
        'operator': row.operator,
        'value': noValue ? '' : value,
      });
    }
    if (rules.isEmpty) {
      setState(() => _error = 'Добавьте хотя бы одно условие со значением.');
      return;
    }
    final priority = int.tryParse(_priority.text.trim()) ?? 100;
    final actions = <String, dynamic>{};
    if (_docType.isNotEmpty) actions['doc_type'] = _docType;
    final actionCategory = _actionCategory.text.trim();
    if (actionCategory.isNotEmpty) actions['category'] = actionCategory;
    final tags = _tags.text
        .split(RegExp(r'[,\n]'))
        .map((e) => e.trim().replaceAll('#', ''))
        .where((e) => e.isNotEmpty)
        .toList();
    if (tags.isNotEmpty) actions['tags'] = tags;
    final buffer = _buffer.text
        .split(RegExp(r'[,\s]+'))
        .map(int.tryParse)
        .whereType<int>()
        .where((e) => e > 0)
        .toList();
    if (buffer.isNotEmpty) actions['buffer_days'] = buffer;
    final retention = int.tryParse(_retention.text.trim());
    if (retention != null && retention > 0) {
      actions['retention_years'] = retention;
    }
    if (_isArchived) actions['is_archived'] = true;
    final templateText = _template.text.trim();
    if (_targetFolderId == null && templateText.isEmpty && actions.isEmpty) {
      setState(
        () => _error = 'Укажите целевую папку или шаблон пути либо хотя бы одно автодействие.',
      );
      return;
    }
    Navigator.pop(
      context,
      _RuleFormResult(
        name: name,
        priority: priority,
        conditions: {'op': _logic, 'rules': rules},
        targetFolderId: _targetFolderId,
        targetPathTemplate: templateText,
        actions: actions,
        minConfidence: _minConfidence,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folderPath = widget.controller.archiveFolderPath(_targetFolderId);
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'Новое правило' : 'Правило автосортировки',
      ),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название правила *',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Условия срабатывания',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('И (AND)'),
                    selected: _logic == 'AND',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _logic = 'AND'),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('ИЛИ (OR)'),
                    selected: _logic == 'OR',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _logic = 'OR'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              for (var i = 0; i < _conditions.length; i++)
                _conditionRow(theme, i),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      setState(() => _conditions.add(_ConditionRow())),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Добавить условие'),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _targetFolderId == null
                          ? 'Целевая папка не выбрана'
                          : 'Целевая папка: ${folderPath ?? ''}',
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickTargetFolder,
                    icon: const Icon(Icons.folder_outlined, size: 17),
                    label: const Text('Выбрать папку'),
                  ),
                  if (_targetFolderId != null)
                    IconButton(
                      tooltip: 'Сбросить папку',
                      onPressed: () => setState(() => _targetFolderId = null),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _template,
                decoration: const InputDecoration(
                  labelText: 'Шаблон пути (динамические папки)',
                  hintText: 'Пожарная безопасность / Предписания МЧС / {year}',
                  helperText: 'Переменные: {year}, {month}, {quarter}, {day}, {issuer}, {owner}, {doc_type}, {category}, {doc_number}. Папка создаётся автоматически.',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Порог автоприменения правила',
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final v in const [0.5, 0.6, 0.7, 0.8, 0.9])
                    ChoiceChip(
                      label: Text('${(v * 100).round()}%'),
                      selected: (_minConfidence - v).abs() < 0.01,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _minConfidence = v),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  'Ниже глобального порога автопереноса правило не переносит документ само, а показывает предложение «Принять».',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                'Автодействия',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _priority,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Приоритет'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _docType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Назначить тип',
                      ),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('Не менять')),
                        DropdownMenuItem(
                          value: 'prescription',
                          child: Text('Предписание'),
                        ),
                        DropdownMenuItem(
                          value: 'standard',
                          child: Text('Стандартный'),
                        ),
                        DropdownMenuItem(
                          value: 'correspondence',
                          child: Text('Переписка'),
                        ),
                        DropdownMenuItem(
                          value: 'contract',
                          child: Text('Договор'),
                        ),
                        DropdownMenuItem(
                          value: 'recurring',
                          child: Text('Периодический регламент'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _docType = v ?? ''),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _actionCategory,
                decoration: const InputDecoration(
                  labelText: 'Категория (автодействие)',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _tags,
                      decoration: const InputDecoration(
                        labelText: 'Авто-теги (через запятую)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _buffer,
                      decoration: const InputDecoration(
                        labelText: 'Буфер дней (30, 14, 7)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _retention,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Хранение, лет',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _isArchived,
                onChanged: (v) => setState(() => _isArchived = v),
                title: const Text('Сразу переносить в Архив'),
                subtitle: const Text(
                  'Иначе документ остаётся на Радаре (при наличии срока)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(onPressed: _save, child: const Text('Сохранить')),
      ],
    );
  }

  Widget _conditionRow(ThemeData theme, int index) {
    final row = _conditions[index];
    final field = _ruleFields.containsKey(row.field) ? row.field : 'issuer';
    final operator = _ruleOperators.containsKey(row.operator)
        ? row.operator
        : 'contains';
    final noValue = _noValueOperators.contains(operator);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 520;
          final fieldBox = DropdownButtonFormField<String>(
            initialValue: field,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Поле', isDense: true),
            items: [
              for (final e in _ruleFields.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => row.field = v ?? 'issuer'),
          );
          final opBox = DropdownButtonFormField<String>(
            initialValue: operator,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Оператор',
              isDense: true,
            ),
            items: [
              for (final e in _ruleOperators.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => row.operator = v ?? 'contains'),
          );
          final valueBox = TextField(
            controller: row.value,
            enabled: !noValue,
            decoration: const InputDecoration(
              labelText: 'Значение',
              hintText: 'МЧС, Ространснадзор, 16-ФЗ…',
              isDense: true,
            ),
          );
          final deleteBtn = IconButton(
            tooltip: 'Удалить условие',
            onPressed: _conditions.length <= 1
                ? null
                : () => setState(() {
                    final removed = _conditions.removeAt(index);
                    removed.dispose();
                  }),
            icon: const Icon(Icons.delete_outline_rounded, size: 19),
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                fieldBox,
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: opBox),
                    deleteBtn,
                  ],
                ),
                const SizedBox(height: 6),
                valueBox,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: fieldBox),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: opBox),
              const SizedBox(width: 8),
              Expanded(flex: 4, child: valueBox),
              deleteBtn,
            ],
          );
        },
      ),
    );
  }
}

class _AiRoutingCard extends StatefulWidget {
  const _AiRoutingCard();

  @override
  State<_AiRoutingCard> createState() => _AiRoutingCardState();
}

class _AiRoutingCardState extends State<_AiRoutingCard> {
  final _baseUrl = TextEditingController();
  final _model = TextEditingController();
  final _apiKey = TextEditingController();
  bool _loaded = false;
  bool _testing = false;
  bool _pulling = false;
  bool _obscureKey = true;
  String? _statusMsg;
  bool _statusOk = false;
  List<String> _models = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final c = AppScope.read(context);
    _baseUrl.text = c.settings.aiBaseUrl;
    _model.text = c.settings.aiModel;
    c.readAiApiKey().then((key) {
      if (!mounted) return;
      _apiKey.text = key;
    });
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _save(AppController c) async {
    await c.updateSettings((s) {
      s.aiBaseUrl = _baseUrl.text.trim();
      s.aiModel = _model.text.trim();
    });
    await c.saveAiApiKey(_apiKey.text);
  }

  Future<void> _test(AppController c) async {
    if (_testing) return;
    await _save(c);
    if (!mounted) return;
    setState(() {
      _testing = true;
      _statusMsg = null;
    });
    final res = await c.testAiRoutingConnection();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusOk = res.ok;
      _statusMsg = res.message;
      _models = res.models;
      if (_model.text.trim().isEmpty && res.models.isNotEmpty) {
        _model.text = res.models.first;
      }
    });
    if (_model.text.trim().isNotEmpty) {
      await c.updateSettings((s) => s.aiModel = _model.text.trim());
    }
  }

  Future<void> _pullModel(AppController c, String target) async {
    final modelName = target.trim();
    if (modelName.isEmpty || _pulling) return;
    await _save(c);
    if (!mounted) return;
    setState(() {
      _pulling = true;
      _statusOk = true;
      _statusMsg = 'Загрузка модели «$modelName» в Ollama… (может занять несколько минут)';
    });
    final res = await c.pullAiOllamaModel(modelName);
    if (!mounted) return;
    setState(() {
      _pulling = false;
      _statusOk = res.ok;
      _statusMsg = res.message;
      if (res.ok) {
        _model.text = modelName;
        if (!_models.contains(modelName)) _models = [..._models, modelName];
      }
    });
    if (res.ok) {
      await c.updateSettings((s) => s.aiModel = modelName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final s = c.settings;
    final theme = Theme.of(context);
    return SectionCard(
      key: const Key('ai-routing-card'),
      title: 'ИИ-сортировка (Локальный ИИ / API)',
      subtitle: 'Уровень 4 после офлайн-правил, ключевых слов и TF-IDF. По умолчанию выключено — работает на 100% локально.',
      icon: Icons.psychology_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const Key('ai-mode-off'),
                label: const Text('Выключено (офлайн)'),
                selected: s.aiRoutingMode == 'off',
                onSelected: (_) =>
                    c.updateSettings((x) => x.aiRoutingMode = 'off'),
              ),
              ChoiceChip(
                key: const Key('ai-mode-local'),
                label: const Text('Локальный ИИ'),
                selected: s.aiRoutingMode == 'local',
                onSelected: (_) {
                  c.updateSettings((x) {
                    x.aiRoutingMode = 'local';
                    if (_baseUrl.text.trim().isEmpty) {
                      final url = AiRoutingConfig.defaultBaseUrlForPreset(
                        x.aiLocalPreset,
                      );
                      x.aiBaseUrl = url;
                      _baseUrl.text = url;
                    }
                  });
                },
              ),
              ChoiceChip(
                key: const Key('ai-mode-api'),
                label: const Text('Свой ИИ API (HTTPS)'),
                selected: s.aiRoutingMode == 'custom_api',
                onSelected: (_) =>
                    c.updateSettings((x) => x.aiRoutingMode = 'custom_api'),
              ),
            ],
          ),
          if (s.aiRoutingMode != 'off') ...[
            const SizedBox(height: 12),
            if (s.aiRoutingMode == 'local') ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in const [
                    ('ollama', 'Ollama'),
                    ('lm_studio', 'LM Studio'),
                    ('llama_cpp', 'llama.cpp'),
                  ])
                    ActionChip(
                      key: Key('ai-preset-${preset.$1}'),
                      label: Text(preset.$2),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final url = AiRoutingConfig.defaultBaseUrlForPreset(
                          preset.$1,
                        );
                        setState(() => _baseUrl.text = url);
                        c.updateSettings((x) {
                          x.aiLocalPreset = preset.$1;
                          x.aiBaseUrl = url;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (s.aiLocalPreset == 'ollama') ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Рекомендуемые:',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    for (final m in AiDocumentRouter.recommendedLocalModels)
                      ActionChip(
                        label: Text(
                          m.label,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: _pulling
                            ? null
                            : () {
                                setState(() => _model.text = m.id);
                                c.updateSettings((x) => x.aiModel = m.id);
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ],
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 320,
                  child: TextField(
                    controller: _baseUrl,
                    decoration: InputDecoration(
                      labelText: s.aiRoutingMode == 'local'
                          ? 'Локальный URL (Ollama / LM Studio / LAN)'
                          : 'HTTPS API Base URL (OpenAI-совместимый)',
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: _model,
                    decoration: const InputDecoration(
                      labelText: 'Модель (например qwen2.5:7b)',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            if (_models.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final m in _models.take(8))
                    ChoiceChip(
                      label: Text(m, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      selected: _model.text.trim() == m,
                      onSelected: (_) {
                        setState(() => _model.text = m);
                        c.updateSettings((x) => x.aiModel = m);
                      },
                    ),
                ],
              ),
            ],
            if (s.aiRoutingMode == 'custom_api') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _apiKey,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText:
                      'API Key (хранится в защищённом хранилище ОС)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.key_outlined, size: 18),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            SwitchListTile(
              key: const Key('ai-redact-pii-switch'),
              contentPadding: EdgeInsets.zero,
              value: s.aiRedactPii,
              onChanged: (v) => c.updateSettings((x) => x.aiRedactPii = v),
              title: const Text('Скрывать персональные данные перед отправкой'),
              subtitle: const Text(
                'Маскирует ИНН, СНИЛС, паспорт, счета, телефоны и email в тексте OCR.',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: s.aiOnlyFallback,
              onChanged: (v) => c.updateSettings((x) => x.aiOnlyFallback = v),
              title: const Text('Использовать ИИ только при низкой уверенности'),
              subtitle: const Text(
                'Сначала срабатывают правила и офлайн-классификатор; ИИ вызывается только если уверенность ниже порога.',
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await _save(c);
                    if (context.mounted) {
                      showSnack(context, 'Настройки ИИ-сортировки сохранены.');
                    }
                  },
                  icon: const Icon(Icons.save_outlined, size: 16),
                  label: const Text('Сохранить'),
                ),
                OutlinedButton.icon(
                  onPressed: _testing ? null : () => _test(c),
                  icon: _testing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering_rounded, size: 16),
                  label: const Text('Проверить и найти модели'),
                ),
                if (s.aiRoutingMode == 'local' && s.aiLocalPreset == 'ollama')
                  OutlinedButton.icon(
                    key: const Key('ai-ollama-pull-btn'),
                    onPressed: _pulling || _testing
                        ? null
                        : () => _pullModel(
                            c,
                            _model.text.trim().isEmpty
                                ? 'qwen2.5:3b'
                                : _model.text.trim(),
                          ),
                    icon: _pulling
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 16),
                    label: const Text('Скачать модель (Ollama)'),
                  ),
              ],
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMsg!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _statusOk
                      ? const Color(0xFF15803D)
                      : theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              s.aiRoutingMode == 'local'
                  ? 'Безопасность: режим «Локальный ИИ» разрешает подключения только к 127.0.0.1, localhost и приватным LAN-адресам.'
                  : 'Безопасность: внешний API разрешён только по HTTPS; отправляется усечённый OCR-текст (до 3000 символов) с маскированием ПДн.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hybrid AI Orchestrator & Iron Curtain Privacy Gate management card
/// (TZ v2.0 §5.1): Gemini Free Tier default + failover cascade + local models.
class _AiOrchestratorCard extends StatefulWidget {
  const _AiOrchestratorCard();

  @override
  State<_AiOrchestratorCard> createState() => _AiOrchestratorCardState();
}

class _AiOrchestratorCardState extends State<_AiOrchestratorCard> {
  List<AiProviderRow> _providers = const [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _reload();
    }
  }

  Future<void> _reload() async {
    final c = AppScope.read(context);
    if (!c.isUnlocked) return;
    final list = await c.listAiProviders();
    if (!mounted) return;
    setState(() => _providers = list);
  }

  Future<void> _addFromPreset(AiProviderPreset preset) async {
    final c = AppScope.read(context);
    final isLocal = AiOrchestrator.isLocalProviderType(preset.providerType);
    final keyCtrl = TextEditingController();
    final endpointCtrl = TextEditingController(text: preset.endpoint);
    final modelCtrl = TextEditingController(text: preset.modelId);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Подключить ${preset.name}'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: endpointCtrl,
                decoration: const InputDecoration(labelText: 'Endpoint URL'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: modelCtrl,
                decoration: const InputDecoration(labelText: 'Модель'),
              ),
              if (!isLocal) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: keyCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key (шифруется K_AI_SECRETS)',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Добавить'),
          ),
        ],
      ),
    );
    final ep = endpointCtrl.text.trim();
    final model = modelCtrl.text.trim();
    final key = keyCtrl.text.trim();
    endpointCtrl.dispose();
    modelCtrl.dispose();
    keyCtrl.dispose();
    if (ok != true || ep.isEmpty || model.isEmpty) return;

    await c.saveAiProvider(
      name: preset.name,
      providerType: preset.providerType,
      endpointOrBotUsername: ep,
      modelId: model,
      apiKeyPlaintext: key.isEmpty ? null : key,
      supportsVision: preset.supportsVision,
      allowRedactedCloud: preset.allowRedactedCloud,
      priorityOrder: preset.priorityOrder,
    );
    await _reload();
    if (mounted) showSnack(context, 'Провайдер «${preset.name}» добавлен.');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final theme = Theme.of(context);
    return SectionCard(
      key: const Key('ai-orchestrator-card'),
      title: 'Гибридный AI-оркестратор и Privacy Gate',
      subtitle:
          'По умолчанию все документы изолированы (AIRGAPPED_LOCAL_ONLY). Внешние API (Gemini Free → Groq → Cerebras → OpenRouter) вызываются только после обратимого обезличивания ПДн.',
      icon: Icons.security_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in AiProviderPreset.catalog)
                ActionChip(
                  avatar: Icon(
                    AiOrchestrator.isLocalProviderType(preset.providerType)
                        ? Icons.computer_rounded
                        : Icons.cloud_outlined,
                    size: 15,
                  ),
                  label: Text(
                    preset.name,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _addFromPreset(preset),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_providers.isEmpty)
            Text(
              'Провайдеры оркестратора пока не добавлены. Выберите пресет выше (ключи шифруются K_AI_SECRETS в SQLCipher).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final p in _providers)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  AiOrchestrator.isLocalProviderType(p.providerType)
                      ? Icons.shield_outlined
                      : Icons.public_outlined,
                  size: 18,
                ),
                title: Text('${p.name} (${p.modelId})'),
                subtitle: Text(
                  'Приоритет ${p.priorityOrder} · ${p.endpointOrBotUsername}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: p.isEnabled == 1,
                      onChanged: (v) async {
                        await c.setAiProviderEnabled(p.id, v);
                        await _reload();
                      },
                    ),
                    IconButton(
                      tooltip: 'Удалить',
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      onPressed: () async {
                        await c.deleteAiProvider(p.id);
                        await _reload();
                      },
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
