import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../ui/widgets/common.dart';
import '../domain/routing_decision.dart';
import 'dry_run_sort_dialog.dart';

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
          subtitle: 'Уровень 1 — жёсткие правила; Уровень 2 — веса ключевых слов папок; Уровень 3 — локальное обучение TF-IDF',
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
          ],
        ),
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
        Text(
          'Пороги: ≥ 80% — автоперенос в папку (с меткой «Авто» и возможностью отката пачки); 50–79% — предложение принять в один клик; < 50% — документ остаётся в Inbox.',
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
        name: result.name,
        priority: result.priority,
        conditions: result.conditions,
        targetPathTemplate: result.targetPathTemplate,
        actions: result.actions,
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
    required this.targetPathTemplate,
    required this.actions,
  });
  final String name;
  final int priority;
  final Map<String, dynamic> conditions;
  final String targetPathTemplate;
  final Map<String, dynamic> actions;
}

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
  late final TextEditingController _value;
  late final TextEditingController _template;
  late final TextEditingController _tags;
  late final TextEditingController _buffer;
  late final TextEditingController _retention;
  String _field = 'issuer';
  String _operator = 'contains';
  String _docType = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _name = TextEditingController(text: r?.name ?? '');
    _priority = TextEditingController(text: '${r?.priority ?? 100}');
    _template = TextEditingController(text: r?.targetPathTemplate ?? '');
    final firstRule = _firstCondition(r?.conditions);
    _field = (firstRule?['field'] ?? 'issuer').toString();
    _operator = (firstRule?['operator'] ?? 'contains').toString();
    _value = TextEditingController(
      text: (firstRule?['value'] ?? '').toString(),
    );
    final actions = r?.actions ?? const <String, dynamic>{};
    _docType = (actions['doc_type'] ?? '').toString();
    final tags = actions['tags'];
    _tags = TextEditingController(text: tags is List ? tags.join(', ') : '');
    final buffer = actions['buffer_days'];
    _buffer = TextEditingController(
      text: buffer is List ? buffer.join(', ') : '',
    );
    _retention = TextEditingController(
      text: actions['retention_years']?.toString() ?? '',
    );
  }

  static Map<String, dynamic>? _firstCondition(Map<String, dynamic>? cond) {
    final rules = cond?['rules'];
    if (rules is List && rules.isNotEmpty && rules.first is Map) {
      return (rules.first as Map).cast<String, dynamic>();
    }
    return null;
  }

  @override
  void dispose() {
    _name.dispose();
    _priority.dispose();
    _value.dispose();
    _template.dispose();
    _tags.dispose();
    _buffer.dispose();
    _retention.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final value = _value.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Укажите название правила.');
      return;
    }
    if (value.isEmpty) {
      setState(
        () => _error =
            'Укажите значение условия (например, МЧС или Ространснадзор).',
      );
      return;
    }
    final priority = int.tryParse(_priority.text.trim()) ?? 100;
    final actions = <String, dynamic>{};
    if (_docType.isNotEmpty) actions['doc_type'] = _docType;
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
    if (retention != null && retention > 0)
      actions['retention_years'] = retention;
    Navigator.pop(
      context,
      _RuleFormResult(
        name: name,
        priority: priority,
        conditions: {
          'op': 'OR',
          'rules': [
            {'field': _field, 'operator': _operator, 'value': value},
          ],
        },
        targetPathTemplate: _template.text.trim(),
        actions: actions,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'Новое правило' : 'Правило автосортировки',
      ),
      content: SizedBox(
        width: 540,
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
                    child: DropdownButtonFormField<String>(
                      initialValue: _field,
                      decoration: const InputDecoration(labelText: 'Поле'),
                      items: const [
                        DropdownMenuItem(
                          value: 'issuer',
                          child: Text('Отправитель / ведомство'),
                        ),
                        DropdownMenuItem(
                          value: 'ocr_text',
                          child: Text('OCR-текст'),
                        ),
                        DropdownMenuItem(
                          value: 'title',
                          child: Text('Название'),
                        ),
                        DropdownMenuItem(
                          value: 'doc_number',
                          child: Text('Номер документа'),
                        ),
                        DropdownMenuItem(
                          value: 'original_filename',
                          child: Text('Имя файла'),
                        ),
                        DropdownMenuItem(value: 'tags', child: Text('Теги')),
                        DropdownMenuItem(
                          value: 'doc_type',
                          child: Text('Тип документа'),
                        ),
                        DropdownMenuItem(
                          value: 'physical_location',
                          child: Text('Место хранения'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _field = v ?? 'issuer'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<String>(
                      initialValue: _operator,
                      decoration: const InputDecoration(labelText: 'Оператор'),
                      items: const [
                        DropdownMenuItem(
                          value: 'contains',
                          child: Text('contains'),
                        ),
                        DropdownMenuItem(
                          value: 'equals',
                          child: Text('equals'),
                        ),
                        DropdownMenuItem(value: 'regex', child: Text('regex')),
                      ],
                      onChanged: (v) =>
                          setState(() => _operator = v ?? 'contains'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _value,
                decoration: const InputDecoration(
                  labelText: 'Значение условия *',
                  hintText: 'МЧС, Ространснадзор, 16-ФЗ…',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _template,
                decoration: const InputDecoration(
                  labelText: 'Шаблон пути (динамические папки)',
                  hintText: 'Пожарная безопасность / Предписания МЧС / {year}',
                  helperText: 'Переменные: {year}, {month}, {issuer}, {owner}',
                ),
              ),
              const SizedBox(height: 8),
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
                      ],
                      onChanged: (v) => setState(() => _docType = v ?? ''),
                    ),
                  ),
                ],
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
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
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
}
