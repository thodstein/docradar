import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../app/scope.dart';
import '../../../../data/models.dart';
import '../../domain/routing_decision.dart';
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
    final actionOnlyFlag = custom['routing_suggestion_action_only'];
    final actionOnlySuggestion =
        (actionOnlyFlag == true ||
            actionOnlyFlag == 'true' ||
            actionOnlyFlag == 1) &&
        view.doc.routingConfirmed == 0 &&
        custom.keys.any((k) => k.startsWith('routing_suggestion_'));
    if (view.doc.routingConfirmed == 1 && path.isNotEmpty) {
      return const SizedBox.shrink();
    }
    var auto = false;
    if (!actionOnlySuggestion &&
        path.isEmpty &&
        view.doc.routingConfirmed == 0 &&
        (view.doc.autoRoutedRuleId ?? '').isNotEmpty) {
      final tree = controller.archiveFolderPath(view.doc.folderId);
      if (tree != null && tree.isNotEmpty) {
        path = tree;
        suggestionFolderId = view.doc.folderId;
        auto = true;
      }
    }
    if (path.isEmpty && !actionOnlySuggestion) return const SizedBox.shrink();
    final confidence = ((view.doc.routingConfidence ?? 0.0) * 100).round();
    final folderId = suggestionFolderId ?? view.doc.folderId;
    final canAccept =
        actionOnlySuggestion ||
        (folderId != null &&
            controller.archiveFolders.any(
              (f) => f.id == folderId && f.isDeleted == 0,
            ));

    Future<void> accept() async {
      if (!canAccept) return;
      await controller.acceptRoutingSuggestion(
        view.id,
        actionOnlySuggestion ? null : folderId,
      );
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

    Future<void> dismiss() async {
      await controller.dismissRoutingSuggestion(view.id);
    }

    final sourceRaw = (custom['routing_suggestion_source'] ?? '').toString().trim();
    final sourceLabel = switch (sourceRaw) {
      'ai_local' => 'Локальный ИИ',
      'ai_api' => 'ИИ API',
      'ml_tfidf' => 'Локальное обучение',
      'taxonomy' => 'Ключевые слова',
      'rule' => 'Правило',
      _ => '',
    };
    final primaryFolderId = suggestionFolderId ?? view.doc.folderId;
    final rawAlts = custom['routing_suggestion_alternatives'];
    final alternatives = <RoutingAlternative>[];
    if (rawAlts is List) {
      for (final item in rawAlts) {
        if (item is Map) {
          final alt = RoutingAlternative.fromJson(
            item.cast<String, dynamic>(),
          );
          if (alt.folderId.isEmpty || alt.folderId == primaryFolderId) continue;
          if (!controller.archiveFolders.any(
            (f) => f.id == alt.folderId && f.isDeleted == 0,
          )) {
            continue;
          }
          if (alternatives.any((a) => a.folderId == alt.folderId)) continue;
          alternatives.add(alt);
          if (alternatives.length >= 2) break;
        }
      }
    }
    final color = auto ? theme.colorScheme.primary : theme.colorScheme.tertiary;
    final sourceSuffix = sourceLabel.isNotEmpty ? ' · $sourceLabel' : '';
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
            actionOnlySuggestion
                ? 'Предложены автодействия правила${confidence > 0 ? ' ($confidence%)' : ''}$sourceSuffix'
                : auto
                ? 'Авто: $path${confidence > 0 ? ' ($confidence%)' : ''}$sourceSuffix'
                : 'Предложено: $path${confidence > 0 ? ' ($confidence%)' : ''}$sourceSuffix',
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
          if (!actionOnlySuggestion)
            OutlinedButton(
              onPressed: controller.busy ? null : change,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Изменить'),
            ),
          if (!auto)
            TextButton(
              onPressed: controller.busy ? null : dismiss,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('Отклонить'),
            ),
          if (alternatives.isNotEmpty)
            for (final alt in alternatives)
              ActionChip(
                key: Key('routing-alt-${alt.folderId}'),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.subdirectory_arrow_right_rounded, size: 14),
                label: Text(
                  '${alt.resolvedPath} (${(alt.confidence * 100).round()}%)',
                  style: const TextStyle(fontSize: 11.5),
                ),
                onPressed: controller.busy
                    ? null
                    : () => controller.acceptRoutingSuggestion(
                          view.id,
                          alt.folderId,
                        ),
              ),
        ],
      ),
    );
  }
}
