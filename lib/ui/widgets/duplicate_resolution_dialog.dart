import 'package:flutter/material.dart';

/// User choice when importing a file whose SHA-256 already exists in the vault.
enum DuplicateResolutionAction { skip, openExisting, addAnyway }

/// Interactive duplicate-file resolution dialog (Archive TZ §2.4).
Future<DuplicateResolutionAction> showDuplicateResolutionDialog(
  BuildContext context, {
  required String filename,
  required String existingTitle,
  required String existingFolderPath,
}) async {
  final result = await showDialog<DuplicateResolutionAction>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.file_copy_outlined, size: 22),
          SizedBox(width: 8),
          Expanded(child: Text('Файл уже есть в хранилище')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Файл «$filename» совпадает по контрольной сумме SHA-256 с уже загруженным документом:',
              style: Theme.of(ctx).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Theme.of(ctx).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    existingTitle,
                    style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    existingFolderPath.isEmpty
                        ? 'Расположение: без папки (реестр / входящие)'
                        : 'Папка: $existingFolderPath',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('dup-action-skip'),
          onPressed: () => Navigator.pop(ctx, DuplicateResolutionAction.skip),
          child: const Text('Пропустить'),
        ),
        OutlinedButton.icon(
          key: const Key('dup-action-open'),
          onPressed: () =>
              Navigator.pop(ctx, DuplicateResolutionAction.openExisting),
          icon: const Icon(Icons.open_in_new_rounded, size: 16),
          label: const Text('Открыть существующий'),
        ),
        FilledButton.icon(
          key: const Key('dup-action-add'),
          onPressed: () =>
              Navigator.pop(ctx, DuplicateResolutionAction.addAnyway),
          icon: const Icon(Icons.add_rounded, size: 16),
          label: const Text('Всё равно добавить'),
        ),
      ],
    ),
  );
  return result ?? DuplicateResolutionAction.skip;
}
