import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../core/templates/template_defaults.dart';
import '../../data/models.dart';
import '../widgets/common.dart';

/// Constructor of user card templates (stored in `saved_presets` with
/// `preset_type = 'card_template'` and synced between devices) on top of the
/// 12 bundled templates.
class TemplatesScreen extends StatelessWidget {
  const TemplatesScreen({super.key});

  Future<void> _edit(BuildContext context, {CardTemplate? template}) async {
    final controller = AppScope.read(context);
    final result = await showDialog<_TemplateFormResult>(
      context: context,
      builder: (_) => _TemplateDialog(template: template),
    );
    if (result == null || !context.mounted) return;
    try {
      await controller.saveCardTemplate(
        id: (template?.id.isEmpty ?? true) ? null : template!.id,
        name: result.name,
        docType: result.docType,
        category: result.category,
        titleHint: result.titleHint,
        icon: result.icon,
        defaultLeadTimeDays: result.leadDays,
        defaultBufferDays: result.buffers,
        estimatedCost: result.estimatedCost,
        recurrenceRule: result.recurrenceRule,
        keyword: result.keyword,
      );
      if (context.mounted)
        showSnack(
          context,
          template == null
              ? 'Шаблон «${result.name}» создан.'
              : 'Шаблон «${result.name}» сохранён.',
        );
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось сохранить шаблон: $e', error: true);
    }
  }

  Future<void> _delete(BuildContext context, CardTemplate template) async {
    final controller = AppScope.read(context);
    final ok = await confirmAction(
      context,
      title: 'Удалить шаблон?',
      message:
          'Пользовательский шаблон «${template.name}» будет удалён. Уже созданные документы не изменятся.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await controller.deleteCardTemplate(template.id);
    if (context.mounted)
      showSnack(context, 'Шаблон «${template.name}» удалён.');
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final all = controller.templates;
    final custom = all.where((t) => !t.id.startsWith('tpl_')).toList();
    final builtin = all.where((t) => t.id.startsWith('tpl_')).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Шаблоны карточек',
                      subtitle: '12 встроенных шаблонов и собственные: тип, категория, окно подачи, буферы напоминаний, стоимость и ключевое слово для автоподбора после OCR',
                      actions: [
                        FilledButton.icon(
                          onPressed: () => _edit(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Новый шаблон'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Пользовательские шаблоны · ${custom.length}',
                      subtitle: 'Хранятся в зашифрованной базе (saved_presets) и синхронизируются между устройствами',
                      icon: Icons.bookmarks_outlined,
                      child: custom.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                'Своих шаблонов пока нет. Нажмите «Новый шаблон», чтобы не заполнять одни и те же поля каждый раз.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : Column(
                              children: [
                                for (var i = 0; i < custom.length; i++) ...[
                                  _TemplateTile(
                                    template: custom[i],
                                    custom: true,
                                    onEdit: () =>
                                        _edit(context, template: custom[i]),
                                    onDelete: () => _delete(context, custom[i]),
                                  ),
                                  if (i < custom.length - 1)
                                    const Divider(height: 1),
                                ],
                              ],
                            ),
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Встроенные шаблоны · ${builtin.length}',
                      subtitle: 'Доступны сразу после установки; нажмите «Копировать в свой», чтобы изменить параметры',
                      icon: Icons.auto_awesome_mosaic_outlined,
                      child: Column(
                        children: [
                          for (var i = 0; i < builtin.length; i++) ...[
                            _TemplateTile(
                              template: builtin[i],
                              custom: false,
                              onEdit: () => _edit(
                                context,
                                template: CardTemplate(
                                  id: '',
                                  name: '${builtin[i].name} (копия)',
                                  icon: builtin[i].icon,
                                  docType: builtin[i].docType,
                                  category: builtin[i].category,
                                  titleHint: builtin[i].titleHint,
                                  fields: builtin[i].fields,
                                  defaultLeadTimeDays:
                                      builtin[i].defaultLeadTimeDays,
                                  defaultBufferDays:
                                      builtin[i].defaultBufferDays,
                                  estimatedCost: builtin[i].estimatedCost,
                                  recurrenceRule: builtin[i].recurrenceRule,
                                  keyword: builtin[i].keyword,
                                ),
                              ),
                            ),
                            if (i < builtin.length - 1)
                              const Divider(height: 1),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TemplateTile extends StatelessWidget {
  const _TemplateTile({
    required this.template,
    required this.custom,
    required this.onEdit,
    this.onDelete,
  });
  final CardTemplate template;
  final bool custom;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = <String>[
      docTypeTitle(template.docType),
      template.category,
      if (template.defaultLeadTimeDays > 0)
        'окно подачи ${template.defaultLeadTimeDays} дн.',
      if (template.estimatedCost != null)
        '≈ ${template.estimatedCost!.toStringAsFixed(0)} ₽',
      if (template.recurrenceRule != null &&
          template.recurrenceRule!.isNotEmpty)
        template.recurrenceRule!,
      if (template.keyword.isNotEmpty) 'ключ: ${template.keyword}',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SoftIcon(
            icon: Icons.description_outlined,
            size: 36,
            color: custom
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        template.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (custom) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'свой',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  meta.join(' · '),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
                if (template.titleHint.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Заголовок: ${template.titleHint}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (template.defaultBufferDays.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Буферы напоминаний: ${template.defaultBufferDays.join(', ')} дн.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: custom ? 'Изменить шаблон' : 'Копировать в свой шаблон',
            onPressed: onEdit,
            icon: Icon(
              custom ? Icons.edit_outlined : Icons.copy_all_rounded,
              size: 19,
            ),
          ),
          if (custom && onDelete != null)
            IconButton(
              tooltip: 'Удалить шаблон',
              onPressed: onDelete,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
    );
  }
}

class _TemplateFormResult {
  const _TemplateFormResult({
    required this.name,
    required this.docType,
    required this.category,
    required this.titleHint,
    required this.icon,
    required this.leadDays,
    required this.buffers,
    required this.estimatedCost,
    required this.recurrenceRule,
    required this.keyword,
  });
  final String name;
  final String docType;
  final String category;
  final String titleHint;
  final String icon;
  final int leadDays;
  final List<int> buffers;
  final double? estimatedCost;
  final String? recurrenceRule;
  final String keyword;
}

class _TemplateDialog extends StatefulWidget {
  const _TemplateDialog({this.template});
  final CardTemplate? template;

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  late final TextEditingController _name;
  late final TextEditingController _category;
  late final TextEditingController _titleHint;
  late final TextEditingController _leadDays;
  late final TextEditingController _buffers;
  late final TextEditingController _cost;
  late final TextEditingController _rule;
  late final TextEditingController _keyword;
  String _docType = 'standard';
  String _icon = 'description';
  String? _error;

  static const _icons = [
    'description',
    'badge',
    'flight',
    'directions_car',
    'shield',
    'workspace_premium',
    'gavel',
    'mail',
    'handshake',
    'medical_services',
    'receipt_long',
    'speed',
  ];

  @override
  void initState() {
    super.initState();
    final t = widget.template;
    _name = TextEditingController(text: t?.name ?? '');
    _category = TextEditingController(text: t?.category ?? '');
    _titleHint = TextEditingController(text: t?.titleHint ?? '');
    _leadDays = TextEditingController(text: '${t?.defaultLeadTimeDays ?? 0}');
    _buffers = TextEditingController(
      text: (t?.defaultBufferDays ?? const [60, 30, 7, 1]).join(', '),
    );
    _cost = TextEditingController(
      text: t?.estimatedCost == null
          ? ''
          : t!.estimatedCost!.toStringAsFixed(0),
    );
    _rule = TextEditingController(text: t?.recurrenceRule ?? '');
    _keyword = TextEditingController(text: t?.keyword ?? '');
    _docType = t?.docType ?? 'standard';
    _icon = (t?.icon.isNotEmpty ?? false) ? t!.icon : 'description';
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _titleHint.dispose();
    _leadDays.dispose();
    _buffers.dispose();
    _cost.dispose();
    _rule.dispose();
    _keyword.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Укажите название шаблона.');
      return;
    }
    final lead = int.tryParse(_leadDays.text.trim()) ?? 0;
    final buffers = _buffers.text
        .split(RegExp(r'[,;\s]+'))
        .where((s) => s.trim().isNotEmpty)
        .map((s) => int.tryParse(s.trim()))
        .whereType<int>()
        .where((v) => v >= 0 && v <= 3650)
        .toList();
    final costText = _cost.text.trim().replaceAll(',', '.');
    final cost = costText.isEmpty ? null : double.tryParse(costText);
    if (costText.isNotEmpty && cost == null) {
      setState(() => _error = 'Стоимость должна быть числом.');
      return;
    }
    Navigator.of(context).pop(
      _TemplateFormResult(
        name: name,
        docType: _docType,
        category: _category.text.trim(),
        titleHint: _titleHint.text.trim(),
        icon: _icon,
        leadDays: lead,
        buffers: buffers.isEmpty ? const [60, 30, 7, 1] : buffers,
        estimatedCost: cost,
        recurrenceRule: _rule.text.trim().isEmpty ? null : _rule.text.trim(),
        keyword: _keyword.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(
        (widget.template?.id.isEmpty ?? true)
            ? 'Новый шаблон карточки'
            : 'Шаблон карточки',
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название шаблона *',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _docType,
                      decoration: const InputDecoration(
                        labelText: 'Тип карточки',
                      ),
                      items: [
                        for (final t in const [
                          'standard',
                          'correspondence',
                          'prescription',
                          'contract',
                          'recurring',
                        ])
                          DropdownMenuItem(
                            value: t,
                            child: Text(docTypeTitle(t)),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _docType = v ?? 'standard'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _icons.contains(_icon)
                          ? _icon
                          : 'description',
                      decoration: const InputDecoration(labelText: 'Иконка'),
                      items: [
                        for (final i in _icons)
                          DropdownMenuItem(value: i, child: Text(i)),
                      ],
                      onChanged: (v) =>
                          setState(() => _icon = v ?? 'description'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _category,
                decoration: const InputDecoration(labelText: 'Категория'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleHint,
                decoration: const InputDecoration(
                  labelText: 'Заголовок по умолчанию',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _leadDays,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Окно подачи, дней',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _cost,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Стоимость, ₽',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _buffers,
                decoration: const InputDecoration(
                  labelText: 'Буферы напоминаний, дней (через запятую)',
                  hintText: '60, 30, 7, 1',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _rule,
                decoration: const InputDecoration(
                  labelText: 'Правило повторения (RRULE)',
                  hintText: 'FREQ=YEARLY;INTERVAL=1',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _keyword,
                decoration: const InputDecoration(
                  labelText: 'Ключевое слово для автоподбора по OCR',
                  hintText: 'ОСАГО',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(onPressed: _save, child: const Text('Сохранить')),
      ],
    );
  }
}
