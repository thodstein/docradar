import 'package:flutter/material.dart';

import '../../../../app/scope.dart';
import '../../../../ui/widgets/document_files.dart';

/// Cross-module collection tray: documents marked on Radar and Archive can be
/// exported together as one bundle (PDF or ZIP).
class BundleTrayBar extends StatelessWidget {
  const BundleTrayBar({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final docs = controller.bundleTrayViews;
    if (docs.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Material(
      elevation: 8,
      color: theme.colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.collections_bookmark_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Сборка пакета: ${docs.length} док. (${docs.take(3).map((d) => d.title).join(', ')}${docs.length > 3 ? '…' : ''})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: controller.clearBundleTray,
                child: const Text('Очистить'),
              ),
              const SizedBox(width: 4),
              OutlinedButton.icon(
                onPressed: () => controller.enterInspectionMode(
                  docs.map((d) => d.id),
                  title: 'Собранный пакет (${docs.length})',
                ),
                icon: const Icon(Icons.visibility_outlined, size: 17),
                label: const Text('Режим показа'),
              ),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      BundleExportDialog(docs: docs, redactions: const {}),
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                label: const Text('Экспорт пакета'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
