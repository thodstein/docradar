import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/dr_date.dart';
import '../widgets/common.dart';
import '../widgets/tag_chip.dart';

/// Tag manager (`/tags`): rename, recolour, merge (by renaming to an existing
/// name) and delete tags. Only tags safe for the current unlock state are
/// shown (`controller.manageableTags`).
class TagsScreen extends StatefulWidget {
  const TagsScreen({super.key});

  @override
  State<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends State<TagsScreen> {
  String? _busyTagId;

  Future<void> _editTag(Tag tag) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _TagEditDialog(tag: tag),
    );
    if (message != null && mounted) showSnack(context, message);
  }

  Future<void> _deleteTag(Tag tag, int count) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить тег #${tag.name}?',
      message:
          'Тег будет снят с $count ${pluralRu(count, 'документа', 'документов', 'документов')}; действие синхронизируется.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busyTagId = tag.id);
    try {
      await AppScope.read(context).deleteTag(tag.id);
      if (mounted) showSnack(context, 'Тег #${tag.name} удалён.');
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          'Не удалось удалить тег: ${friendlyTagError(e)}',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busyTagId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final tags = controller.manageableTags;
    final usage = controller.visibleTagUsage;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Теги и метки',
                      subtitle:
                          'Цвета, переименование, объединение и удаление тегов · всего: ${tags.length}',
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      child: tags.isEmpty
                          ? const EmptyState(
                              icon: Icons.sell_outlined,
                              title: 'Тегов пока нет',
                              message: 'Добавляйте теги в карточках документов — здесь можно настроить их цвет и объединить дубли.',
                            )
                          : Column(
                              children: [
                                for (var i = 0; i < tags.length; i++) ...[
                                  _TagRow(
                                    tag: tags[i],
                                    count: usage[tags[i].id] ?? 0,
                                    busy: _busyTagId == tags[i].id,
                                    onEdit: () => _editTag(tags[i]),
                                    onDelete: () => _deleteTag(
                                      tags[i],
                                      usage[tags[i].id] ?? 0,
                                    ),
                                  ),
                                  if (i < tags.length - 1)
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

class _TagRow extends StatelessWidget {
  const _TagRow({
    required this.tag,
    required this.count,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
  });

  final Tag tag;
  final int count;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TagChip(
          name: tag.name,
          colorHex: tag.colorHex,
          onTap: busy ? null : onEdit,
        ),
        Text(
          '$count док.',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Переименовать и настроить цвет',
          visualDensity: VisualDensity.compact,
          onPressed: busy ? null : onEdit,
          icon: const Icon(Icons.edit_outlined, size: 19),
        ),
        IconButton(
          tooltip: 'Удалить тег',
          visualDensity: VisualDensity.compact,
          onPressed: busy ? null : onDelete,
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 19,
            color: theme.colorScheme.error,
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 340) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: info,
                ),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 8),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _TagColorOption {
  const _TagColorOption(this.label, this.hex);
  final String label;
  final String? hex;
}

String _normalizeHex(String? hex) =>
    (hex ?? '').trim().replaceFirst('#', '').toUpperCase();

bool _sameColor(String? a, String? b) => _normalizeHex(a) == _normalizeHex(b);

/// User-facing error text for tag mutations without leaking stack traces or
/// storage internals.
String friendlyTagError(Object error) {
  if (error is ArgumentError) {
    final m = error.message;
    if (m != null && '$m'.trim().isNotEmpty) return '$m';
  }
  if (error is StateError) {
    final m = error.message;
    if (m.trim().isNotEmpty) return m;
  }
  return 'Не удалось выполнить операцию. Попробуйте ещё раз.';
}

class _TagEditDialog extends StatefulWidget {
  const _TagEditDialog({required this.tag});
  final Tag tag;

  @override
  State<_TagEditDialog> createState() => _TagEditDialogState();
}

class _TagEditDialogState extends State<_TagEditDialog> {
  late final TextEditingController _nameController;
  String? _color;
  bool _saving = false;
  String? _error;

  static const _palette = <_TagColorOption>[
    _TagColorOption('Бирюза', '#0E5B63'),
    _TagColorOption('Синий', '#2B6CB0'),
    _TagColorOption('Зелёный', '#2E7D4F'),
    _TagColorOption('Янтарный', '#B26A00'),
    _TagColorOption('Красный', '#B42318'),
    _TagColorOption('Фиолетовый', '#6D28D9'),
    _TagColorOption('Бирюзовый', '#0F766E'),
    _TagColorOption('Графит', '#6B7280'),
    _TagColorOption('Без цвета', null),
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.tag.name);
    _color = widget.tag.colorHex;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Укажите название тега.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller = AppScope.read(context);
    try {
      final result = await controller.renameTag(widget.tag.id, name);
      var finalTag = result;
      if (!_sameColor(_color, result.colorHex)) {
        try {
          finalTag = await controller.setTagColor(result.id, _color);
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _color = result.colorHex;
            _error =
                'Имя сохранено, но цвет изменить не удалось: ${friendlyTagError(e)}';
          });
          return;
        }
      }
      if (!mounted) return;
      final merged = result.id != widget.tag.id;
      Navigator.of(context).pop(
        merged
            ? 'Тег #${widget.tag.name} объединён с #${finalTag.name}.'
            : 'Тег #${finalTag.name} сохранён.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyTagError(e);
      });
    }
  }

  Widget _colorChip(BuildContext context, _TagColorOption option) {
    final theme = Theme.of(context);
    final selected = _sameColor(_color, option.hex);
    final dotColor = option.hex == null
        ? null
        : tagDisplayColor(option.hex, theme.colorScheme.primary);
    return ChoiceChip(
      selected: selected,
      selectedColor: theme.colorScheme.primaryContainer,
      labelStyle: theme.textTheme.labelMedium?.copyWith(
        color: selected
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurface,
      ),
      onSelected: _saving
          ? null
          : (_) => setState(() {
              _color = option.hex;
              _error = null;
            }),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: dotColor ?? Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: dotColor == null
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.onSurface.withValues(alpha: 0.2),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(option.label),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Тег #${widget.tag.name}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                autofocus: true,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Название тега'),
              ),
              const SizedBox(height: 8),
              Text(
                'Если тег с таким именем уже есть, он будет объединён с существующим.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Text('Цвет метки', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in _palette) _colorChip(context, option),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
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
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
