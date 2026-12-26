import 'package:flutter/material.dart';

import '../../../app/scope.dart';
import '../domain/folder_set.dart';
import '../domain/routing_decision.dart';
import 'semantic_grouping_dialog.dart';
import 'widgets/folder_tree_widget.dart';

Future<String?> showDryRunSortDialog(
  BuildContext context, {
  List<String>? documentIds,
  bool onlyInbox = false,
  FolderSet? initialFolderSet,
}) async {
  final batchId = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => DryRunSortDialog(
      documentIds: documentIds,
      onlyInbox: onlyInbox,
      initialFolderSet: initialFolderSet,
    ),
  );
  if (batchId != null && context.mounted) {
    final controller = AppScope.read(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: const Text('Автосортировка применена.'),
        action: SnackBarAction(
          label: 'Отменить (Undo)',
          onPressed: () => controller.undoRoutingBatch(batchId),
        ),
      ),
    );
  }
  return batchId;
}

class _DryRow {
  _DryRow({
    required this.decision,
    required this.title,
    required this.currentPath,
    this.workspaceId,
  });

  RoutingDecision decision;
  final String title;
  final String currentPath;
  final String? workspaceId;
  bool selected = true;
}

/// Batch sort Dry Run table: document | current folder | proposed folder |
/// reason/source | confidence %, with per-row checkboxes and manual override.
class DryRunSortDialog extends StatefulWidget {
  const DryRunSortDialog({
    super.key,
    this.documentIds,
    this.onlyInbox = false,
    this.initialFolderSet,
  });
  final List<String>? documentIds;
  final bool onlyInbox;
  final FolderSet? initialFolderSet;

  @override
  State<DryRunSortDialog> createState() => _DryRunSortDialogState();
}

class _DryRunSortDialogState extends State<DryRunSortDialog> {
  List<_DryRow>? _rows;
  String? _error;
  bool _busy = false;
  bool _cancelRequested = false;
  int _progressDone = 0;
  int _progressTotal = 0;
  FolderSet? _activeSet;

  @override
  void initState() {
    super.initState();
    _activeSet = widget.initialFolderSet;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _cancelRequested = false;
      _progressDone = 0;
      _progressTotal = 0;
      _error = null;
    });
    try {
      final decisions = await controller.previewBatchSort(
        documentIds: widget.documentIds,
        onlyInbox: widget.onlyInbox,
        folderSet: _activeSet,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
          });
        },
        isCancelled: () => _cancelRequested || !mounted,
      );
      final rows = <_DryRow>[];
      for (final d in decisions) {
        final view = controller.viewById(d.documentId);
        rows.add(
          _DryRow(
            decision: d,
            title: view?.title ?? d.documentId,
            workspaceId: view?.doc.workspaceId,
            currentPath:
                controller.archiveFolderPath(view?.doc.folderId) ??
                'Без папки / Неразобранное',
          ),
        );
      }
      if (mounted) {
        setState(() {
          _rows = rows;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Не удалось построить предпросмотр: $e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _overrideFolder(_DryRow row) async {
    final controller = AppScope.read(context);
    final picked = await showArchiveFolderPicker(
      context,
      controller.archiveFolders,
      selectedId: row.decision.targetFolderId,
      workspaceId: row.workspaceId,
      title: 'Папка для «${row.title}»',
    );
    if (picked == null || picked == '__root__') return;
    final path =
        controller.archiveFolderPath(picked) ?? row.decision.resolvedPath;
    setState(() {
      row.decision = RoutingDecision(
        documentId: row.decision.documentId,
        targetFolderId: picked,
        resolvedPath: path,
        confidence: row.decision.confidence,
        source: row.decision.source,
        reason: '${row.decision.reason} (папка изменена вручную)',
        matchedRuleId: row.decision.matchedRuleId,
        autoActions: row.decision.autoActions,
        alternatives: row.decision.alternatives,
      );
    });
  }

  void _selectAlternative(_DryRow row, RoutingAlternative alt) {
    final prev = row.decision;
    final pool = <RoutingAlternative>[];
    void addUnique(RoutingAlternative candidate) {
      if (candidate.folderId.isEmpty) return;
      if (pool.any((a) => a.folderId == candidate.folderId)) return;
      pool.add(candidate);
    }

    if ((prev.targetFolderId ?? '').isNotEmpty) {
      addUnique(
        RoutingAlternative(
          folderId: prev.targetFolderId!,
          resolvedPath: prev.resolvedPath,
          confidence: prev.confidence,
          source: prev.source,
        ),
      );
    }
    for (final existing in prev.alternatives) {
      addUnique(existing);
    }
    addUnique(alt);
    setState(() {
      row.decision = RoutingDecision(
        documentId: prev.documentId,
        targetFolderId: alt.folderId,
        resolvedPath: alt.resolvedPath,
        confidence: alt.confidence,
        source: alt.source,
        reason: 'Выбрана альтернатива (${_sourceLabel(alt.source)})',
        matchedRuleId: prev.matchedRuleId,
        autoActions: prev.autoActions,
        alternatives: pool,
      );
    });
  }

  Future<void> _apply() async {
    final rows = _rows ?? const <_DryRow>[];
    final approved = rows
        .where((r) => r.selected)
        .map((r) => r.decision)
        .toList();
    if (approved.isEmpty) return;
    final controller = AppScope.read(context);
    setState(() => _busy = true);
    try {
      final batchId = await controller.applyRoutingBatch(approved);
      if (!mounted) return;
      Navigator.pop(context, batchId);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Не удалось применить сортировку: $e';
          _busy = false;
        });
      }
    }
  }

  static String _sourceLabel(String source) => switch (source) {
    'rule' => 'Правило',
    'taxonomy' => 'Ключевые слова',
    'ml_tfidf' => 'Локальное обучение',
    'ai_local' => 'Локальный ИИ',
    'ai_api' => 'ИИ API',
    _ => source,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final folderSets = controller.folderSets;
    final rows = _rows;
    final selectedCount = rows?.where((r) => r.selected).length ?? 0;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.auto_awesome_rounded),
          const SizedBox(width: 8),
          const Expanded(child: Text('Предпросмотр автосортировки (Dry Run)')),
          if (rows != null && rows.isNotEmpty)
            Chip(label: Text('Выбрано $selectedCount из ${rows.length}')),
        ],
      ),
      content: SizedBox(
        width: 860,
        height: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('Папки архива'),
                  selected: _activeSet == null,
                  onSelected: _busy
                      ? null
                      : (_) {
                          setState(() => _activeSet = null);
                          _load();
                        },
                ),
                for (final fs in folderSets)
                  ChoiceChip(
                    label: Text('Сет: ${fs.name}'),
                    selected: _activeSet?.id == fs.id,
                    onSelected: _busy
                        ? null
                        : (_) {
                            setState(() => _activeSet = fs);
                            _load();
                          },
                  ),
                ActionChip(
                  avatar: const Icon(Icons.hub_outlined, size: 15),
                  label: const Text('По смыслу…'),
                  onPressed: _busy
                      ? null
                      : () {
                          Navigator.pop(context);
                          showSemanticGroupingDialog(
                            context,
                            documentIds: widget.documentIds,
                            onlyInbox: widget.onlyInbox,
                          );
                        },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _busy && (rows == null || _progressTotal > 0)
                  ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LinearProgressIndicator(
                              value: _progressTotal > 0
                                  ? (_progressDone / _progressTotal).clamp(
                                      0.0,
                                      1.0,
                                    )
                                  : null,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _progressTotal > 0
                                  ? 'Обработано $_progressDone из $_progressTotal…'
                                  : 'Классификация документов…',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => _cancelRequested = true),
                              icon: const Icon(Icons.stop_rounded, size: 16),
                              label: const Text('Отмена'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _error != null && rows == null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              )
            : rows == null || rows.isEmpty
            ? Center(
                child: Text(
                  'Нет документов для автосортировки. Подключите пресеты или создайте правила и папки с ключевыми словами.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              )
            : Column(
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                for (final r in rows) {
                                  r.selected = true;
                                }
                              }),
                        icon: const Icon(Icons.select_all_rounded, size: 17),
                        label: const Text('Выбрать все'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                for (final r in rows) {
                                  r.selected = false;
                                }
                              }),
                        icon: const Icon(Icons.deselect_rounded, size: 17),
                        label: const Text('Снять все'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final wide = constraints.maxWidth >= 680;
                        if (wide) {
                          return Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      theme.colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: DefaultTextStyle(
                                  style: theme.textTheme.labelMedium!.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                  child: const Row(
                                    children: [
                                      SizedBox(width: 40),
                                      Expanded(
                                        flex: 3,
                                        child: Text('Документ'),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text('Текущая папка'),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Text('Предложенная папка'),
                                      ),
                                      Expanded(flex: 2, child: Text('Причина')),
                                      SizedBox(
                                        width: 54,
                                        child: Text(
                                          'Увер.',
                                          textAlign: TextAlign.right,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Expanded(
                                child: ListView.separated(
                                  itemCount: rows.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1),
                                  itemBuilder: (_, i) => _wideRow(rows[i]),
                                ),
                              ),
                            ],
                          );
                        }
                        return ListView.separated(
                          itemCount: rows.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) => _narrowRow(rows[i]),
                        );
                      },
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        FilledButton.icon(
          onPressed: _busy || rows == null || selectedCount == 0
              ? null
              : _apply,
          icon: _busy
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check_rounded, size: 18),
          label: Text('Применить выбранное ($selectedCount)'),
        ),
      ],
    );
  }

  Widget _wideRow(_DryRow row) {
    final theme = Theme.of(context);
    final conf = (row.decision.confidence * 100).round();
    return InkWell(
      onTap: _busy ? null : () => setState(() => row.selected = !row.selected),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Checkbox(
                value: row.selected,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => row.selected = v ?? false),
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                row.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                row.currentPath,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: _busy ? null : () => _overrideFolder(row),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            row.decision.resolvedPath.isEmpty
                                ? '—'
                                : row.decision.resolvedPath,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                  if (row.decision.alternatives.any(
                    (a) => a.folderId != row.decision.targetFolderId,
                  )) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final alt
                            in row.decision.alternatives
                                .where(
                                  (a) =>
                                      a.folderId != row.decision.targetFolderId,
                                )
                                .take(2))
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${alt.resolvedPath} (${(alt.confidence * 100).round()}%)',
                              style: const TextStyle(fontSize: 10.5),
                            ),
                            onPressed: _busy
                                ? null
                                : () => _selectAlternative(row, alt),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Tooltip(
                message: row.decision.reason,
                child: Text(
                  '${_sourceLabel(row.decision.source)} · ${row.decision.reason}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
            SizedBox(
              width: 54,
              child: Text(
                '$conf%',
                textAlign: TextAlign.right,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: conf >= 80
                      ? const Color(0xFF15803D)
                      : theme.colorScheme.tertiary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _narrowRow(_DryRow row) {
    final theme = Theme.of(context);
    final conf = (row.decision.confidence * 100).round();
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      leading: Checkbox(
        value: row.selected,
        onChanged: _busy
            ? null
            : (v) => setState(() => row.selected = v ?? false),
      ),
      title: Text(
        row.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Сейчас: ${row.currentPath}'),
          InkWell(
            onTap: _busy ? null : () => _overrideFolder(row),
            child: Text(
              '→ ${row.decision.resolvedPath.isEmpty ? '—' : row.decision.resolvedPath}',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (row.decision.alternatives.any(
            (a) => a.folderId != row.decision.targetFolderId,
          ))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final alt
                      in row.decision.alternatives
                          .where(
                            (a) => a.folderId != row.decision.targetFolderId,
                          )
                          .take(2))
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${alt.resolvedPath} (${(alt.confidence * 100).round()}%)',
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _selectAlternative(row, alt),
                    ),
                ],
              ),
            ),
          Text(
            '${_sourceLabel(row.decision.source)} · ${row.decision.reason} · $conf%',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
