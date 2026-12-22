import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../app/scope.dart';
import '../../../../data/models.dart';
import 'folder_tree_widget.dart';

/// Quick-action bar above a document card:
/// * medium confidence suggestion: «Предложено: path (74%) → [Принять] [Изменить]»
/// * auto-routed doc (confirmed=0): «Авто: path» with confirm/change actions.
class RoutingSuggestionBar extends StatelessWidget {
  const RoutingSuggestionBar({super.key, required this.view});
  final DocumentView view;

  static Map<String, dynamic> _customFields(DocumentView v) {
    try {
      final raw = v.doc.customFieldsJson;
      if (raw.trim().isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    if (controller.archiveFolders.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final custom = _customFields(view);
    String path = (custom['routing_suggestion_path'] ?? '').toString().trim();
    String? suggestionFolderId = custom['routing_suggestion_folder_id']
        ?.toString();
    if (view.doc.routingConfirmed == 1 && path.isNotEmpty) {
      return const SizedBox.shrink();
    }
    var auto = false;
    if (path.isEmpty &&
        view.doc.routingConfirmed == 0 &&
        (view.doc.autoRoutedRuleId ?? '').isNotEmpty) {
      final tree = controller.archiveFolderPath(view.doc.folderId);
      if (tree != null && tree.isNotEmpty) {
        path = tree;
        suggestionFolderId = view.doc.folderId;
        auto = true;
      }
    }
    if (path.isEmpty) return const SizedBox.shrink();
    final confidence = ((view.doc.routingConfidence ?? 0.0) * 100).round();
    final folderId = suggestionFolderId ?? view.doc.folderId;
    final canAccept =
        folderId != null &&
        controller.archiveFolders.any(
          (f) => f.id == folderId && f.isDeleted == 0,
        );

    Future<void> accept() async {
      if (!canAccept) return;
      await controller.acceptRoutingSuggestion(view.id, folderId);
    }

    Future<void> change() async {
      final picked = await showArchiveFolderPicker(
        context,
        controller.archiveFolders,
        selectedId: folderId,
        workspaceId: view.doc.workspaceId,
        title: 'Исправить папку документа',
      );
      if (picked == null || picked == '__root__') return;
      await controller.acceptRoutingSuggestion(view.id, picked);
    }

    final color = auto ? theme.colorScheme.primary : theme.colorScheme.tertiary;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            auto ? Icons.auto_awesome_rounded : Icons.lightbulb_outline_rounded,
            size: 18,
            color: color,
          ),
          Text(
            auto
                ? 'Авто: $path${confidence > 0 ? ' ($confidence%)' : ''}'
                : 'Предложено: $path${confidence > 0 ? ' ($confidence%)' : ''}',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          if (canAccept)
            FilledButton.tonal(
              onPressed: controller.busy ? null : accept,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Принять'),
            ),
          OutlinedButton(
            onPressed: controller.busy ? null : change,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Изменить'),
          ),
        ],
      ),
    );
  }
}
