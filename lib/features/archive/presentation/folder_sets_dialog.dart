import 'package:flutter/material.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../ui/widgets/common.dart';
import '../domain/folder_set.dart';
import 'dry_run_sort_dialog.dart';

Future<void> showFolderSetsDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (_) => const FolderSetsDialog(),
  );
}

/// Manage reusable custom folder sets («Свой сет папок с названиями») for
/// Sorting 2.0. Users can enter folder trees line-by-line (optionally with
/// keywords and descriptions), snapshot the current Archive tree, or run Dry
/// Run sorting strictly against a chosen set.
class FolderSetsDialog extends StatefulWidget {
  const FolderSetsDialog({super.key});

  @override
  State<FolderSetsDialog> createState() => _FolderSetsDialogState();
}

class _FolderSetsDialogState extends State<FolderSetsDialog> {
  Future<void> _editSet(AppController controller, FolderSet? existing) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _FolderSetEditorDialog(
        controller: controller,
        existing: existing,
      ),
    );
    if (saved == true && mounted) {
      showSnack(context, 'Сет папок сохранён.');
    }
  }

  Future<void> _snapshotArchive(AppController controller) async {
    final nameCtrl = TextEditingController(
      text: 'Текущий архив (${controller.archiveFolders.length} папок)',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить текущие папки как сет'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Название сета'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await controller.saveCurrentArchiveAsFolderSet(name: name);
      if (mounted) showSnack(context, 'Сет «$name» создан из папок архива.');
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final sets = controller.folderSets;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.create_new_folder_outlined),
          SizedBox(width: 8),
          Expanded(child: Text('Свои сеты папок для сортировки')),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 430,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('folder-set-create-btn'),
                  onPressed: () => _editSet(controller, null),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Создать сет'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.archiveFolders.isEmpty
                      ? null
                      : () => _snapshotArchive(controller),
                  icon: const Icon(Icons.content_copy_rounded, size: 16),
                  label: const Text('Из текущих папок архива'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: sets.isEmpty
                  ? Center(
                      child: Text(
                        'Своих сетов пока нет.\n'
                        'Создайте сет со списком нужных папок — при сортировке документы '
                        'будут разложены строго по ним (недостающие папки создадутся автоматически).',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: sets.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final fs = sets[i];
                        return ListTile(
                          title: Text(
                            fs.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'Папок: ${fs.entries.length}'
                            '${fs.description.isNotEmpty ? ' · ${fs.description}' : ''}\n'
                            '${fs.entries.take(3).map((e) => e.normalizedPath).join(' • ')}'
                            '${fs.entries.length > 3 ? ' …' : ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                          isThreeLine: true,
                          trailing: Wrap(
                            spacing: 4,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  showDryRunSortDialog(
                                    context,
                                    initialFolderSet: fs,
                                  );
                                },
                                icon: const Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 16,
                                ),
                                label: const Text('Сортировать'),
                              ),
                              IconButton(
                                tooltip: 'Изменить',
                                onPressed: () => _editSet(controller, fs),
                                icon: const Icon(Icons.edit_outlined, size: 19),
                              ),
                              IconButton(
                                tooltip: 'Удалить',
                                onPressed: () async {
                                  await controller.deleteFolderSet(fs.id);
                                  if (context.mounted) {
                                    showSnack(
                                      context,
                                      'Сет «${fs.name}» удалён.',
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('folder-sets-close-btn'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}

class _FolderSetEditorDialog extends StatefulWidget {
  const _FolderSetEditorDialog({
    required this.controller,
    required this.existing,
  });

  final AppController controller;
  final FolderSet? existing;

  @override
  State<_FolderSetEditorDialog> createState() => _FolderSetEditorDialogState();
}

class _FolderSetEditorDialogState extends State<_FolderSetEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _linesCtrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _descCtrl = TextEditingController(text: widget.existing?.description ?? '');
    _linesCtrl = TextEditingController(
      text: widget.existing?.toLines() ??
          'Бухгалтерия / Счета и оплаты | счет, оплат, ндс | Входящие и исходящие счета\n'
              'Договоры / Поставщики | договор, соглашение, акт\n'
              'Личное / Авто | осаго, каско, стс, птс, штраф\n',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _linesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'Новый сет папок' : 'Изменить сет папок',
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('folder-set-name-field'),
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Название сета *',
                  hintText: 'Например: Бухгалтерия 2026',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Описание (необязательно)',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Папки (по одной на строку). Формат:\n'
                'Путь / Подпапка | ключевое1, ключевое2 | описание для ИИ',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('folder-set-lines-field'),
                controller: _linesCtrl,
                minLines: 7,
                maxLines: 14,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          key: const Key('folder-set-save-btn'),
          onPressed: () async {
            final name = _nameCtrl.text.trim();
            final entries = FolderSet.parseLines(_linesCtrl.text);
            if (name.isEmpty) {
              setState(() => _error = 'Укажите название сета.');
              return;
            }
            if (entries.isEmpty) {
              setState(() => _error = 'Добавьте хотя бы одну папку.');
              return;
            }
            try {
              await widget.controller.saveFolderSet(
                id: widget.existing?.id,
                name: name,
                description: _descCtrl.text.trim(),
                entries: entries,
              );
              if (mounted) Navigator.pop(context, true);
            } catch (e) {
              if (mounted) setState(() => _error = '$e');
            }
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
