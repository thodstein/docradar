import 'package:flutter/material.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../core/archive/auto_router/semantic_clustering_engine.dart';
import '../../../ui/widgets/common.dart';
import '../domain/folder_set.dart';

Future<String?> showSemanticGroupingDialog(
  BuildContext context, {
  List<String>? documentIds,
  bool onlyInbox = false,
}) async {
  final batchId = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => SemanticGroupingDialog(
      documentIds: documentIds,
      onlyInbox: onlyInbox,
    ),
  );
  if (batchId != null && context.mounted) {
    final controller = AppScope.read(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: const Text('Смысловая группировка применена.'),
        action: SnackBarAction(
          label: 'Отменить (Undo)',
          onPressed: () => controller.undoRoutingBatch(batchId),
        ),
      ),
    );
  }
  return batchId;
}

class _EditableCluster {
  _EditableCluster({
    required this.id,
    required this.folderPath,
    required this.documentIds,
    required this.cohesion,
    required this.reason,
    required this.source,
    required this.topTerms,
    required this.isMisc,
    bool? selected,
  }) : selected = selected ?? !isMisc;

  final String id;
  String folderPath;
  List<String> documentIds;
  final double cohesion;
  final String reason;
  final String source;
  final List<String> topTerms;
  final bool isMisc;
  bool selected;

  SemanticCluster toCluster() => SemanticCluster(
    id: id,
    folderPath: folderPath,
    documentIds: List<String>.from(documentIds),
    cohesion: cohesion,
    reason: reason,
    source: source,
    topTerms: topTerms,
    isMisc: isMisc,
  );
}

/// Interactive preview for semantic auto-grouping without predefined folders:
/// users can tweak granularity, rename/merge groups, move individual documents,
/// save the resulting structure as a custom FolderSet, or apply with 1-click Undo.
class SemanticGroupingDialog extends StatefulWidget {
  const SemanticGroupingDialog({
    super.key,
    this.documentIds,
    this.onlyInbox = false,
  });

  final List<String>? documentIds;
  final bool onlyInbox;

  @override
  State<SemanticGroupingDialog> createState() => _SemanticGroupingDialogState();
}

class _SemanticGroupingDialogState extends State<SemanticGroupingDialog> {
  ClusterGranularity _granularity = ClusterGranularity.balanced;
  late bool _onlyInbox = widget.onlyInbox;
  bool _useAi = true;
  bool _busy = false;
  String? _error;
  List<_EditableCluster> _clusters = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final raw = await controller.previewSemanticGrouping(
        documentIds: widget.documentIds,
        onlyInbox: _onlyInbox,
        granularity: _granularity,
        useAi: _useAi && controller.currentAiRoutingConfig.isEnabled,
      );
      if (!mounted) return;
      setState(() {
        _clusters = [
          for (final c in raw)
            _EditableCluster(
              id: c.id,
              folderPath: c.folderPath,
              documentIds: List<String>.from(c.documentIds),
              cohesion: c.cohesion,
              reason: c.reason,
              source: c.source,
              topTerms: c.topTerms,
              isMisc: c.isMisc,
            ),
        ];
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Не удалось выполнить группировку: $e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _renameCluster(_EditableCluster c) async {
    final ctrl = TextEditingController(text: c.folderPath);
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать предложенную папку'),
        content: TextField(
          key: const Key('semantic-rename-field'),
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Путь папки (можно через /)',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next == null || next.isEmpty || !mounted) return;
    setState(() => c.folderPath = next);
  }

  Future<void> _mergeInto(_EditableCluster source) async {
    final others = _clusters.where((c) => c.id != source.id).toList();
    if (others.isEmpty) return;
    final targetId = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Объединить «${source.folderPath}» с…'),
        children: [
          for (final o in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o.id),
              child: Text('${o.folderPath} (${o.documentIds.length})'),
            ),
        ],
      ),
    );
    if (targetId == null || !mounted) return;
    setState(() {
      final target = _clusters.firstWhere((c) => c.id == targetId);
      for (final id in source.documentIds) {
        if (!target.documentIds.contains(id)) target.documentIds.add(id);
      }
      _clusters.removeWhere((c) => c.id == source.id);
    });
  }

  Future<void> _moveDoc(_EditableCluster from, String docId) async {
    final others = _clusters.where((c) => c.id != from.id).toList();
    if (others.isEmpty) return;
    final targetId = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Переместить документ в группу'),
        children: [
          for (final o in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o.id),
              child: Text('${o.folderPath} (${o.documentIds.length})'),
            ),
        ],
      ),
    );
    if (targetId == null || !mounted) return;
    setState(() {
      from.documentIds.remove(docId);
      final target = _clusters.firstWhere((c) => c.id == targetId);
      if (!target.documentIds.contains(docId)) target.documentIds.add(docId);
      if (from.documentIds.isEmpty) {
        _clusters.removeWhere((c) => c.id == from.id);
      }
    });
  }

  Future<void> _saveAsFolderSet(AppController controller) async {
    final chosen = _clusters.where((c) => c.selected && !c.isMisc).toList();
    if (chosen.isEmpty) {
      showSnack(context, 'Нет выбранных тематических групп для сохранения.');
      return;
    }
    final nameCtrl = TextEditingController(text: 'Смысловые папки');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить структуру как свой сет папок'),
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
    final entries = [
      for (final c in chosen)
        FolderSetEntry(
          path: c.folderPath,
          keywords: c.topTerms,
          description: c.reason,
        ),
    ];
    await controller.saveFolderSet(
      name: name,
      description: 'Создано смысловой группировкой',
      entries: entries,
    );
    if (mounted) showSnack(context, 'Сет «$name» сохранён.');
  }

  Future<void> _apply(AppController controller) async {
    final approved = _clusters
        .where((c) => c.selected && c.documentIds.isNotEmpty)
        .map((c) => c.toCluster())
        .toList();
    if (approved.isEmpty) return;
    setState(() => _busy = true);
    try {
      final batchId = await controller.applySemanticGrouping(approved);
      if (!mounted) return;
      Navigator.pop(context, batchId);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Ошибка применения: $e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final aiEnabled = controller.currentAiRoutingConfig.isEnabled;
    final selectedDocs = _clusters
        .where((c) => c.selected)
        .fold<int>(0, (acc, c) => acc + c.documentIds.length);
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.hub_outlined),
          const SizedBox(width: 8),
          const Expanded(child: Text('Смысловая группировка документов')),
          if (_clusters.isNotEmpty)
            Chip(label: Text('Групп: ${_clusters.length} · док.: $selectedDocs')),
        ],
      ),
      content: SizedBox(
        width: 820,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final g in ClusterGranularity.values)
                  ChoiceChip(
                    key: Key('semantic-granularity-${g.name}'),
                    label: Text(g.labelRu),
                    selected: _granularity == g,
                    onSelected: _busy
                        ? null
                        : (_) {
                            setState(() => _granularity = g);
                            _run();
                          },
                  ),
                FilterChip(
                  label: const Text('Только Входящие'),
                  selected: _onlyInbox,
                  onSelected: _busy
                      ? null
                      : (v) {
                          setState(() => _onlyInbox = v);
                          _run();
                        },
                ),
                if (aiEnabled)
                  FilterChip(
                    label: const Text('Усилить ИИ'),
                    selected: _useAi,
                    onSelected: _busy
                        ? null
                        : (v) {
                            setState(() => _useAi = v);
                            _run();
                          },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _busy
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    )
                  : _clusters.isEmpty
                  ? Center(
                      child: Text(
                        'Нет документов для смысловой группировки.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    )
                  : ListView.builder(
                      itemCount: _clusters.length,
                      itemBuilder: (_, i) {
                        final c = _clusters[i];
                        final sourceTag = switch (c.source) {
                          'ai_local' => 'Локальный ИИ',
                          'ai_api' => 'ИИ API',
                          _ => 'Офлайн TF-IDF',
                        };
                        return Card(
                          key: Key('semantic-cluster-${c.id}'),
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 8),
                          color: theme.colorScheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: ExpansionTile(
                            initiallyExpanded: i < 3,
                            leading: Checkbox(
                              value: c.selected,
                              onChanged: (v) =>
                                  setState(() => c.selected = v ?? false),
                            ),
                            title: Text(
                              '${c.folderPath} (${c.documentIds.length})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '$sourceTag · ${c.reason}',
                              style: theme.textTheme.bodySmall,
                            ),
                            trailing: Wrap(
                              spacing: 2,
                              children: [
                                IconButton(
                                  key: Key('semantic-rename-${c.id}'),
                                  tooltip: 'Переименовать',
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () => _renameCluster(c),
                                ),
                                if (_clusters.length > 1)
                                  IconButton(
                                    tooltip: 'Объединить с другой группой',
                                    icon: const Icon(
                                      Icons.merge_type_rounded,
                                      size: 18,
                                    ),
                                    onPressed: () => _mergeInto(c),
                                  ),
                              ],
                            ),
                            children: [
                              for (final docId in c.documentIds)
                                ListTile(
                                  dense: true,
                                  leading: const Icon(
                                    Icons.description_outlined,
                                    size: 16,
                                  ),
                                  title: Text(
                                    controller.viewById(docId)?.title ?? docId,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: _clusters.length > 1
                                      ? TextButton(
                                          onPressed: () => _moveDoc(c, docId),
                                          child: const Text('В другую'),
                                        )
                                      : null,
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
        OutlinedButton.icon(
          onPressed: _busy || _clusters.isEmpty
              ? null
              : () => _saveAsFolderSet(controller),
          icon: const Icon(Icons.bookmark_add_outlined, size: 17),
          label: const Text('Сохранить как сет'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        FilledButton.icon(
          key: const Key('semantic-apply-btn'),
          onPressed: _busy || selectedDocs == 0 ? null : () => _apply(controller),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text('Применить ($selectedDocs)'),
        ),
      ],
    );
  }
}
