import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/database/app_database.dart';
import '../../data/document_repository.dart';
import '../../data/models.dart';
import '../../features/dossiers/domain/inspection_checklist.dart';
import '../widgets/common.dart';
import '../widgets/document_files.dart';
import '../widgets/new_document_dialog.dart';

class DossiersScreen extends StatefulWidget {
  const DossiersScreen({super.key, this.initialDossierId});

  final String? initialDossierId;

  @override
  State<DossiersScreen> createState() => _DossiersScreenState();
}

class _DossiersScreenState extends State<DossiersScreen> {
  String? _selectedId;
  DossierMatrix? _matrix;
  bool _loadingMatrix = false;
  int _token = 0;
  Object? _lastViews;
  List<Dossier>? _lastDossiers;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialDossierId;
  }

  @override
  void didUpdateWidget(covariant DossiersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDossierId != oldWidget.initialDossierId &&
        widget.initialDossierId != null) {
      _select(widget.initialDossierId!);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.of(context);
    final dossiers = controller.dossiers;
    final views = controller.visibleViews;
    final viewsKey = views
        .map((v) => '${v.id}:${v.doc.updatedAt}:${v.status.name}')
        .join('\u0000');
    final current = _resolveSelected(dossiers);
    if (_selectedId != current && current != null) {
      _selectedId = current;
      _matrix = null;
    }
    final viewsChanged = _lastViews != viewsKey;
    if (viewsChanged) {
      _matrix = null;
    }
    if (_lastDossiers != dossiers ||
        viewsChanged ||
        (_matrix == null && current != null && !_loadingMatrix)) {
      _lastDossiers = dossiers;
      _lastViews = viewsKey;
      if (current != null) {
        // ignore: discarded_futures
        _reload();
      } else if (_matrix != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _matrix = null);
        });
      }
    }
  }

  String? _resolveSelected(List<Dossier> dossiers) {
    if (dossiers.isEmpty) return null;
    if (_selectedId != null && dossiers.any((d) => d.id == _selectedId))
      return _selectedId;
    return dossiers.first.id;
  }

  void _select(String id) {
    if (_selectedId == id) return;
    setState(() {
      _selectedId = id;
      _matrix = null;
      _loadingMatrix = true;
    });
    // ignore: discarded_futures
    _reload();
  }

  Future<void> _reload() async {
    final id = _selectedId;
    if (id == null) return;
    final controller = AppScope.read(context);
    final token = ++_token;
    setState(() => _loadingMatrix = true);
    try {
      final m = await controller.repo.computeDossierMatrix(
        id,
        allViews: controller.visibleViews,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _matrix = m;
        _loadingMatrix = false;
      });
    } catch (_) {
      if (mounted && token == _token) setState(() => _loadingMatrix = false);
    }
  }

  Future<void> _createDossier() async {
    final controller = AppScope.read(context);
    final input = await showDialog<_DossierInput>(
      context: context,
      builder: (_) => const _DossierDialog(),
    );
    if (input == null || !mounted) return;
    try {
      final d = await controller.repo.createDossier(
        name: input.name,
        description: input.description,
        ownerFilter: input.ownerFilter,
        templateId: input.templateId,
        workspaceId: controller.workspaces.isEmpty
            ? null
            : controller.workspaces.first.id,
      );
      await controller.refresh();
      if (!mounted) return;
      setState(() {
        _selectedId = d.id;
        _matrix = null;
      });
      await _reload();
      if (mounted)
        showSnack(
          context,
          'Досье «${d.name}» создано${input.templateId != null ? ' по шаблону' : ''}.',
        );
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось создать досье: $e', error: true);
    }
  }

  Future<void> _editDossier(Dossier dossier) async {
    final controller = AppScope.read(context);
    final input = await showDialog<_DossierInput>(
      context: context,
      builder: (_) => _DossierDialog(existing: dossier),
    );
    if (input == null || !mounted) return;
    try {
      await controller.repo.updateDossier(
        dossier.id,
        name: input.name,
        description: input.description,
        ownerFilter: input.ownerFilter,
      );
      await controller.refresh();
      await _reload();
      if (mounted) showSnack(context, 'Досье обновлено.');
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось сохранить досье: $e', error: true);
    }
  }

  Future<void> _deleteDossier(Dossier dossier) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить досье?',
      message:
          'Досье «${dossier.name}» и его список требований будут удалены. Сами документы останутся в реестре.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.deleteDossier(dossier.id);
    await controller.refresh();
    if (mounted) {
      setState(() {
        _selectedId = null;
        _matrix = null;
      });
      showSnack(context, 'Досье удалено.');
    }
  }

  Future<void> _togglePin(Dossier dossier) async {
    final controller = AppScope.read(context);
    final pinned = dossier.isPinned != 1;
    try {
      await controller.repo.updateDossier(dossier.id, isPinned: pinned);
      await controller.refresh();
      if (mounted) {
        showSnack(
          context,
          pinned
              ? 'Досье закреплено на обзоре.'
              : 'Досье откреплено от обзора.',
        );
      }
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          'Не удалось изменить закрепление досье: $e',
          error: true,
        );
      }
    }
  }

  Future<void> _editRequirement(
    DossierMatrix matrix, {
    DossierRequirement? existing,
  }) async {
    final controller = AppScope.read(context);
    final input = await showDialog<_RequirementInput>(
      context: context,
      builder: (_) => _RequirementDialog(existing: existing),
    );
    if (input == null || !mounted) return;
    try {
      if (existing == null) {
        await controller.repo.addRequirement(
          matrix.dossier.id,
          input.title,
          ruleJson: input.ruleJson,
          mandatory: input.mandatory,
        );
      } else {
        await controller.repo.updateRequirement(
          existing.id,
          title: input.title,
          mandatory: input.mandatory,
          ruleJson: input.ruleJson,
          clearRule: input.ruleJson == null,
        );
      }
      await controller.refresh();
      await _reload();
      if (mounted)
        showSnack(
          context,
          existing == null ? 'Требование добавлено.' : 'Требование сохранено.',
        );
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось сохранить требование: $e', error: true);
    }
  }

  Future<void> _linkDocument(
    DossierMatrix matrix,
    DossierRequirementStatus row, {
    bool detach = false,
  }) async {
    final controller = AppScope.read(context);
    try {
      if (detach) {
        await controller.repo.updateRequirement(
          row.requirement.id,
          clearLink: true,
        );
      } else {
        final docId = await showDialog<String>(
          context: context,
          builder: (_) => _PickDocumentDialog(
            title: 'Привязать к «${row.requirement.title}»',
            candidates: matrix.candidateDocuments,
            allViews: controller.activeViews,
          ),
        );
        if (docId == null) return;
        await controller.repo.updateRequirement(
          row.requirement.id,
          linkedDocumentId: docId,
        );
      }
      await controller.refresh();
      await _reload();
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось обновить требование: $e', error: true);
    }
  }

  Future<void> _deleteRequirement(DossierRequirementStatus row) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить требование?',
      message: 'Требование «${row.requirement.title}» будет удалено из досье.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.deleteRequirement(row.requirement.id);
    await controller.refresh();
    await _reload();
  }

  Future<void> _buildDossierBundle(DossierMatrix matrix) async {
    final views = <String, DocumentView>{};
    for (final row in matrix.rows) {
      final d = row.document;
      if (d != null && row.isPresent) views.putIfAbsent(d.id, () => d);
    }
    if (views.isEmpty) {
      showSnack(
        context,
        'В досье нет актуальных документов — привяжите их к требованиям, чтобы собрать пакет.',
        error: true,
      );
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BundleExportDialog(
        docs: views.values.toList(),
        redactions: const {},
        initialMode: 'pdf',
      ),
    );
  }

  Future<void> _dossierQr(Dossier dossier, DossierMatrix? matrix) async {
    final controller = AppScope.read(context);
    final m = matrix;
    await showDialog<void>(
      context: context,
      builder: (_) => QrLabelDialog(
        uri: controller.dossierUri(dossier.id),
        title: dossier.name,
        subtitle: [
          'Досье',
          if (m != null)
            'комплектность ${m.requiredPresent}/${m.requiredTotal}',
          if ((dossier.ownerFilter ?? '').trim().isNotEmpty)
            dossier.ownerFilter!.trim(),
        ].join(' · '),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final dossiers = controller.dossiers;
    final selected = _resolveSelected(dossiers);
    final dossier = selected == null
        ? null
        : dossiers.where((d) => d.id == selected).firstOrNull;
    final matrix = _matrix != null && _matrix!.dossier.id == selected
        ? _matrix
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        final pad = wide ? 28.0 : 16.0;
        final list = _DossierList(
          dossiers: dossiers,
          selectedId: selected,
          matrixFor: (id) =>
              matrix != null && matrix.dossier.id == id ? matrix : null,
          allViews: controller.visibleViews,
          onSelect: _select,
          onCreate: _createDossier,
          onTogglePin: _togglePin,
        );
        final detail = dossier == null
            ? SectionCard(
                child: EmptyState(
                  icon: Icons.rule_folder_outlined,
                  title: 'Досье пока нет',
                  message: 'Досье — это чек-лист комплектности: список обязательных документов (например, для техосмотра, сделки с автомобилем или проверки инспекции) и матрица «есть / нет». Создайте первое из шаблона или с нуля.',
                  action: FilledButton.icon(
                    onPressed: _createDossier,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Создать досье'),
                  ),
                ),
              )
            : _DossierDetail(
                repo: controller.repo,
                dossier: dossier,
                matrix: matrix,
                loading: _loadingMatrix && matrix == null,
                onEdit: () => _editDossier(dossier),
                onDelete: () => _deleteDossier(dossier),
                onBundle: matrix == null
                    ? null
                    : () => _buildDossierBundle(matrix),
                onQr: () => _dossierQr(dossier, matrix),
                onAddRequirement: () =>
                    matrix == null ? null : _editRequirement(matrix),
                onEditRequirement: (row) => matrix == null
                    ? null
                    : _editRequirement(matrix, existing: row.requirement),
                onLink: (row) =>
                    matrix == null ? null : _linkDocument(matrix, row),
                onDetach: (row) => matrix == null
                    ? null
                    : _linkDocument(matrix, row, detach: true),
                onDeleteRequirement: _deleteRequirement,
                onOpenDocument: (id) => context.go('/doc/$id'),
              );

        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Досье и комплектность',
                      subtitle: 'Матрица «есть / нет» для обязательных документов: ручная привязка или автоподбор по правилам',
                      actions: [
                        FilledButton.icon(
                          onPressed: _createDossier,
                          icon: const Icon(
                            Icons.create_new_folder_outlined,
                            size: 18,
                          ),
                          label: const Text('Новое досье'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 340, child: list),
                          const SizedBox(width: 16),
                          Expanded(child: detail),
                        ],
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [list, const SizedBox(height: 14), detail],
                      ),
                    const SizedBox(height: 20),
                    _ChecklistsSection(
                      key: const Key('dossiers-checklists-section'),
                      checklists: controller.allChecklists,
                      docs: controller.visibleViews,
                      onCreate: () => _createChecklistDialog(context),
                      onDelete: (id) async {
                        await controller.deleteInspectionChecklist(id);
                        if (context.mounted) {
                          showSnack(context, 'Чек-лист удалён.');
                        }
                      },
                      onBuildBundle: (docIds) async {
                        final matched = controller.visibleViews
                            .where((v) => docIds.contains(v.id))
                            .toList();
                        if (matched.isEmpty) {
                          showSnack(
                            context,
                            'Нет подходящих документов для сборки пакета.',
                            error: true,
                          );
                          return;
                        }
                        await showDialog<void>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => BundleExportDialog(
                            docs: matched,
                            redactions: const {},
                            initialMode: 'pdf',
                          ),
                        );
                      },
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

class _DossierList extends StatelessWidget {
  const _DossierList({
    required this.dossiers,
    required this.selectedId,
    required this.matrixFor,
    required this.allViews,
    required this.onSelect,
    required this.onCreate,
    required this.onTogglePin,
  });

  final List<Dossier> dossiers;
  final String? selectedId;
  final DossierMatrix? Function(String id) matrixFor;
  final List<DocumentView> allViews;
  final ValueChanged<String> onSelect;
  final VoidCallback onCreate;
  final ValueChanged<Dossier> onTogglePin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dossiers.isEmpty)
          SectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Шаблоны досье', style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                Text(
                  'При создании досье можно выбрать готовый набор требований:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                for (final t in VaultRepository.dossierTemplates)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.rule_folder_outlined,
                          size: 17,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${t.description} · требований: ${t.items.length}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        for (final d in dossiers)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _DossierCard(
              dossier: d,
              matrix: matrixFor(d.id),
              selected: d.id == selectedId,
              allViews: allViews,
              onTap: () => onSelect(d.id),
              onTogglePin: () => onTogglePin(d),
            ),
          ),
        if (dossiers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Выберите досье слева, чтобы увидеть матрицу комплектности. Требование считается выполненным, если связанный документ не просрочен.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
      ],
    );
  }
}

class _DossierCard extends StatelessWidget {
  const _DossierCard({
    required this.dossier,
    required this.matrix,
    required this.selected,
    required this.allViews,
    required this.onTap,
    required this.onTogglePin,
  });
  final Dossier dossier;
  final DossierMatrix? matrix;
  final bool selected;
  final List<DocumentView> allViews;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = matrix;
    final progress = m == null
        ? null
        : (m.requiredTotal == 0 ? 0.0 : m.completeness.clamp(0.0, 1.0));
    final color = m == null
        ? theme.colorScheme.primary
        : (m.isComplete
              ? DocRadarColors.trafficOk
              : (m.requiredPresent == 0
                    ? DocRadarColors.trafficNeutral
                    : DocRadarColors.trafficWarning));
    final statusFg = trafficForegroundColor(color, theme.brightness);
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.09)
          : theme.colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SoftIcon(
                    icon: Icons.rule_folder_rounded,
                    size: 36,
                    color: color,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dossier.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                          ),
                        ),
                        if ((dossier.ownerFilter ?? '').trim().isNotEmpty)
                          Text(
                            'Владелец: ${dossier.ownerFilter!.trim()}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: dossier.isPinned == 1
                        ? 'Открепить от обзора'
                        : 'Закрепить на обзоре',
                    onPressed: onTogglePin,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 36,
                    ),
                    iconSize: 18,
                    icon: Icon(
                      dossier.isPinned == 1
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                    ),
                  ),
                ],
              ),
              if ((dossier.description ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  dossier.description!.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (m == null)
                Text(
                  'Расчёт комплектности…',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          color: color,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${m.requiredPresent}/${m.requiredTotal}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: statusFg,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  m.requiredTotal == 0
                      ? 'Нет обязательных требований'
                      : (m.isComplete
                            ? 'Комплект полный'
                            : 'Не хватает: ${m.requiredTotal - m.requiredPresent}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusFg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DossierDetail extends StatelessWidget {
  const _DossierDetail({
    required this.repo,
    required this.dossier,
    required this.matrix,
    required this.loading,
    required this.onEdit,
    required this.onDelete,
    required this.onBundle,
    required this.onQr,
    required this.onAddRequirement,
    required this.onEditRequirement,
    required this.onLink,
    required this.onDetach,
    required this.onDeleteRequirement,
    required this.onOpenDocument,
  });

  final VaultRepository repo;
  final Dossier dossier;
  final DossierMatrix? matrix;
  final bool loading;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onBundle;
  final VoidCallback onQr;
  final VoidCallback? onAddRequirement;
  final void Function(DossierRequirementStatus row) onEditRequirement;
  final void Function(DossierRequirementStatus row) onLink;
  final void Function(DossierRequirementStatus row) onDetach;
  final Future<void> Function(DossierRequirementStatus row) onDeleteRequirement;
  final ValueChanged<String> onOpenDocument;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = matrix;
    final color = m == null
        ? theme.colorScheme.primary
        : (m.isComplete
              ? DocRadarColors.trafficOk
              : (m.requiredTotal == 0
                    ? DocRadarColors.trafficNeutral
                    : DocRadarColors.trafficWarning));
    final colorFg = trafficForegroundColor(color, theme.brightness);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SoftIcon(
                    icon: Icons.rule_folder_rounded,
                    size: 48,
                    color: color,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dossier.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if ((dossier.description ?? '').trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              dossier.description!.trim(),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                          ),
                        if ((dossier.ownerFilter ?? '').trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Фильтр владельца: ${dossier.ownerFilter!.trim()}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'QR-этикетка досье',
                    onPressed: onQr,
                    icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Изменить досье',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Удалить досье',
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: onBundle,
                  icon: const Icon(Icons.folder_zip_outlined, size: 18),
                  label: const Text('Собрать пакет досье'),
                ),
              ),
              const SizedBox(height: 14),
              if (m == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        loading
                            ? 'Расчёт матрицы комплектности…'
                            : 'Нет данных',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: m.requiredTotal == 0
                              ? 0
                              : m.completeness.clamp(0.0, 1.0),
                          minHeight: 9,
                          color: color,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      m.requiredTotal == 0
                          ? '—'
                          : '${(m.completeness * 100).round()}%',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colorFg,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _StatChip(
                      label: 'Обязательных',
                      value: '${m.requiredPresent} из ${m.requiredTotal}',
                      color: color,
                    ),
                    _StatChip(
                      label: 'Все требования',
                      value: '${m.present} из ${m.total}',
                      color: DocRadarColors.petrol,
                    ),
                    _StatChip(
                      label: 'Не хватает',
                      value: '${m.requiredTotal - m.requiredPresent}',
                      color: m.requiredTotal - m.requiredPresent > 0
                          ? DocRadarColors.trafficWarning
                          : DocRadarColors.trafficOk,
                    ),
                    if (m.rows.any((r) => r.isExpired))
                      _StatChip(
                        label: 'Просрочено',
                        value: '${m.rows.where((r) => r.isExpired).length}',
                        color: DocRadarColors.trafficOverdue,
                      ),
                  ],
                ),
                if (m.rows.isNotEmpty && m.requiredTotal > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Icon(
                          m.isComplete
                              ? Icons.verified_rounded
                              : Icons.info_outline_rounded,
                          size: 17,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            m.isComplete
                                ? 'Комплект полный: все обязательные документы в наличии и не просрочены.'
                                : 'Для комплектности не хватает обязательных документов: ${m.requiredTotal - m.requiredPresent}. Привяжите существующий документ или загрузите недостающий.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorFg,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        SectionCard(
          title:
              'Требования к комплектности${m == null ? '' : ' · ${m.rows.length}'}',
          subtitle: 'Нажмите на документ, чтобы открыть карточку. Просроченный документ не засчитывается как наличие.',
          icon: Icons.checklist_rtl_rounded,
          trailing: FilledButton.tonalIcon(
            onPressed: onAddRequirement,
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Требование'),
          ),
          child: m == null
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              : m.rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: EmptyState(
                    icon: Icons.playlist_add_rounded,
                    title: 'Требований пока нет',
                    message: 'Добавьте обязательные документы вручную или по правилу автоподбора (категория, тип, тег, слово в названии).',
                    action: OutlinedButton.icon(
                      onPressed: onAddRequirement,
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Добавить требование'),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < m.rows.length; i++) ...[
                      _RequirementRow(
                        row: m.rows[i],
                        onOpen: (id) => onOpenDocument(id),
                        onLink: () => onLink(m.rows[i]),
                        onDetach: () => onDetach(m.rows[i]),
                        onEdit: () => onEditRequirement(m.rows[i]),
                        onDelete: () => onDeleteRequirement(m.rows[i]),
                      ),
                      if (i < m.rows.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = trafficForegroundColor(color, theme.brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({
    required this.row,
    required this.onOpen,
    required this.onLink,
    required this.onDetach,
    required this.onEdit,
    required this.onDelete,
  });
  final DossierRequirementStatus row;
  final ValueChanged<String> onOpen;
  final VoidCallback onLink;
  final VoidCallback onDetach;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final req = row.requirement;
    final doc = row.document;
    final mandatory = req.isMandatory == 1;
    final stateColor = row.isPresent
        ? DocRadarColors.trafficOk
        : (row.isExpired
              ? DocRadarColors.trafficOverdue
              : (mandatory
                    ? DocRadarColors.trafficWarning
                    : DocRadarColors.trafficNeutral));
    final statusLabel = row.isExpired
        ? 'Просрочен'
        : (doc != null
              ? 'Есть'
              : (mandatory ? 'Отсутствует' : 'Нет (необязательно)'));
    final statusIcon = row.isPresent
        ? Icons.check_circle_rounded
        : (row.isExpired
              ? Icons.error_rounded
              : (doc != null
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded));
    final rule = AutoMatchRule.tryParse(req.autoMatchRuleJson);
    final stateFg = trafficForegroundColor(stateColor, theme.brightness);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(statusIcon, size: 22, color: stateColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      req.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: stateColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        statusLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: stateFg,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (!mandatory)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'необязательно',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                if (doc != null)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onOpen(doc.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SoftIcon(
                            icon: docTypeIconData(doc.doc.docType),
                            color: doc.status.color,
                            size: 30,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  doc.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 2,
                                  children: [
                                    StatusPill(
                                      status: doc.status,
                                      compact: true,
                                    ),
                                    if (doc.effectiveDueDate != null)
                                      Text(
                                        deadlineSummary(doc),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    if ((row.matchedBy ?? '').isNotEmpty)
                                      Text(
                                        row.matchedBy!,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                              fontStyle: FontStyle.italic,
                                            ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Документ не найден в реестре',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (rule != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.08,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 12,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                rule.labelRu,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                if (rule != null && doc != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Правило: ${rule.labelRu}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Действия с требованием',
            onSelected: (v) {
              switch (v) {
                case 'link':
                  onLink();
                case 'detach':
                  onDetach();
                case 'edit':
                  onEdit();
                case 'delete':
                  onDelete();
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'link',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link_rounded, size: 18),
                  title: Text('Привязать документ'),
                ),
              ),
              if ((req.linkedDocumentId ?? '').isNotEmpty)
                const PopupMenuItem(
                  value: 'detach',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.link_off_rounded, size: 18),
                    title: Text('Снять ручную привязку'),
                  ),
                ),
              const PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.edit_outlined, size: 18),
                  title: Text('Изменить требование'),
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    'Удалить требование',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Dialogs
// -----------------------------------------------------------------------------

class _DossierInput {
  const _DossierInput({
    required this.name,
    required this.description,
    required this.ownerFilter,
    this.templateId,
  });
  final String name;
  final String description;
  final String ownerFilter;
  final String? templateId;
}

class _DossierDialog extends StatefulWidget {
  const _DossierDialog({this.existing});
  final Dossier? existing;

  @override
  State<_DossierDialog> createState() => _DossierDialogState();
}

class _DossierDialogState extends State<_DossierDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _owner;
  String? _templateId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _description = TextEditingController(
      text: widget.existing?.description ?? '',
    );
    _owner = TextEditingController(text: widget.existing?.ownerFilter ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _owner.dispose();
    super.dispose();
  }

  void _pickTemplate(String? id) {
    setState(() {
      _templateId = id;
      if (id == null) return;
      final tpl = VaultRepository.dossierTemplates
          .where((t) => t.id == id)
          .firstOrNull;
      if (tpl == null) return;
      if (_name.text.trim().isEmpty) _name.text = tpl.name;
      if (_description.text.trim().isEmpty) _description.text = tpl.description;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.existing != null;
    final tpl = _templateId == null
        ? null
        : VaultRepository.dossierTemplates
              .where((t) => t.id == _templateId)
              .firstOrNull;
    return AlertDialog(
      title: Text(editing ? 'Изменить досье' : 'Новое досье'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!editing) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _templateId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Шаблон набора требований',
                    prefixIcon: Icon(Icons.auto_awesome_outlined, size: 18),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('С нуля (без шаблона)'),
                    ),
                    for (final t in VaultRepository.dossierTemplates)
                      DropdownMenuItem<String?>(
                        value: t.id,
                        child: Text(
                          '${t.name} · ${t.items.length} треб.',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _pickTemplate,
                ),
                if (tpl != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tpl.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final item in tpl.items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              '• ${item.title}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название досье *',
                  prefixIcon: Icon(Icons.folder_special_outlined, size: 18),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Описание (для чего комплект)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _owner,
                decoration: const InputDecoration(
                  labelText: 'Фильтр по владельцу (необязательно)',
                  hintText:
                      'Например: Иванов — в досье попадут только его документы',
                  prefixIcon: Icon(Icons.person_search_outlined, size: 18),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (_name.text.trim().isEmpty) {
              setState(() => _error = 'Укажите название досье.');
              return;
            }
            Navigator.of(context).pop(
              _DossierInput(
                name: _name.text.trim(),
                description: _description.text.trim(),
                ownerFilter: _owner.text.trim(),
                templateId: _templateId,
              ),
            );
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(editing ? 'Сохранить' : 'Создать'),
        ),
      ],
    );
  }
}

class _RequirementInput {
  const _RequirementInput({
    required this.title,
    required this.mandatory,
    this.ruleJson,
  });
  final String title;
  final bool mandatory;
  final String? ruleJson;
}

class _RequirementDialog extends StatefulWidget {
  const _RequirementDialog({this.existing});
  final DossierRequirement? existing;

  @override
  State<_RequirementDialog> createState() => _RequirementDialogState();
}

class _RequirementDialogState extends State<_RequirementDialog> {
  late final TextEditingController _title;
  final _category = TextEditingController();
  final _tag = TextEditingController();
  final _titleContains = TextEditingController();
  final _keyword = TextEditingController();
  String? _docType;
  late bool _mandatory;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _title = TextEditingController(text: ex?.title ?? '');
    _mandatory = ex == null ? true : ex.isMandatory == 1;
    final rule = AutoMatchRule.tryParse(ex?.autoMatchRuleJson);
    if (rule != null) {
      _category.text = rule.category ?? '';
      _tag.text = rule.tag ?? '';
      _titleContains.text = rule.titleContains ?? '';
      _keyword.text = rule.keyword ?? '';
      _docType = (rule.docType ?? '').isEmpty ? null : rule.docType;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _category.dispose();
    _tag.dispose();
    _titleContains.dispose();
    _keyword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.existing != null;
    return AlertDialog(
      title: Text(editing ? 'Требование к комплектности' : 'Новое требование'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название документа / требования *',
                  prefixIcon: Icon(Icons.checklist_rounded, size: 18),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _mandatory,
                onChanged: (v) => setState(() => _mandatory = v),
                title: const Text('Обязательное требование'),
                subtitle: Text(
                  'Учитывается в проценте комплектности',
                  style: theme.textTheme.labelSmall,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Автоподбор документа (необязательно)',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Если заполнить хотя бы одно условие, DocRadar автоматически подберёт самый свежий непросроченный документ из реестра. Ручная привязка всегда имеет приоритет.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _docType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Тип документа',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Любой'),
                  ),
                  for (final e in docTypeOptions.entries)
                    DropdownMenuItem<String?>(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _docType = v),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _category,
                      decoration: const InputDecoration(
                        labelText: 'Категория',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _tag,
                      decoration: const InputDecoration(
                        labelText: 'Тег',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _titleContains,
                      decoration: const InputDecoration(
                        labelText: 'Слово в названии',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _keyword,
                      decoration: const InputDecoration(
                        labelText: 'Ключевое слово в тексте',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (_title.text.trim().isEmpty) {
              setState(() => _error = 'Укажите название требования.');
              return;
            }
            final rule = AutoMatchRule(
              category: _category.text.trim().isEmpty
                  ? null
                  : _category.text.trim(),
              docType: _docType,
              tag: _tag.text.trim().isEmpty ? null : _tag.text.trim(),
              titleContains: _titleContains.text.trim().isEmpty
                  ? null
                  : _titleContains.text.trim(),
              keyword: _keyword.text.trim().isEmpty
                  ? null
                  : _keyword.text.trim(),
            );
            Navigator.of(context).pop(
              _RequirementInput(
                title: _title.text.trim(),
                mandatory: _mandatory,
                ruleJson: rule.isEmpty ? null : rule.toJson(),
              ),
            );
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(editing ? 'Сохранить' : 'Добавить'),
        ),
      ],
    );
  }
}

class _PickDocumentDialog extends StatefulWidget {
  const _PickDocumentDialog({
    required this.title,
    required this.candidates,
    required this.allViews,
  });
  final String title;
  final List<DocumentView> candidates;
  final List<DocumentView> allViews;

  @override
  State<_PickDocumentDialog> createState() => _PickDocumentDialogState();
}

class _PickDocumentDialogState extends State<_PickDocumentDialog> {
  final _search = TextEditingController();
  bool _showAll = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _search.text.trim().toLowerCase();
    final source = _showAll ? widget.allViews : widget.candidates;
    final list =
        source
            .where(
              (v) =>
                  q.isEmpty ||
                  '${v.title} ${v.doc.docNumber ?? ''} ${v.doc.issuer ?? ''} ${v.doc.category ?? ''}'
                      .toLowerCase()
                      .contains(q),
            )
            .toList()
          ..sort((a, b) => _statusRank(a).compareTo(_statusRank(b)));
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 540,
        height: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Поиск по реестру',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                ChoiceChip(
                  label: Text('Активные (${widget.candidates.length})'),
                  selected: !_showAll,
                  onSelected: (_) => setState(() => _showAll = false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Все документы (${widget.allViews.length})'),
                  selected: _showAll,
                  onSelected: (_) => setState(() => _showAll = true),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _showAll ? 'Документы не найдены.' : 'Нет подходящих активных документов. Переключитесь на «Все документы» или загрузите документ в реестр.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final v in list)
                          ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            leading: Icon(
                              docTypeIconData(v.doc.docType),
                              color: v.status.color,
                              size: 20,
                            ),
                            title: Text(
                              v.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''} · ${v.status.labelRu}',
                              style: theme.textTheme.labelSmall,
                            ),
                            trailing: StatusPill(
                              status: v.status,
                              compact: true,
                            ),
                            onTap: () => Navigator.of(context).pop(v.id),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
      ],
    );
  }

  static int _statusRank(DocumentView v) => switch (v.status) {
    TrafficStatus.overdue => 1,
    TrafficStatus.critical => 2,
    TrafficStatus.warning => 3,
    TrafficStatus.inProgress => 4,
    TrafficStatus.ok => 5,
    TrafficStatus.done => 6,
    TrafficStatus.archived => 7,
  };
}

Future<void> _createChecklistDialog(BuildContext context) async {
  final controller = AppScope.read(context);
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  final linesCtrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Новый чек-лист проверки'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название чек-листа *',
                  hintText: 'Например: Проверка Роспотребнадзора',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Описание'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: linesCtrl,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Пункты (по одному в строке)',
                  hintText: 'Название: слово1, слово2\nДоговор аренды: договор, аренд',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            if (nameCtrl.text.trim().isEmpty) return;
            Navigator.pop(ctx, true);
          },
          child: const Text('Создать'),
        ),
      ],
    ),
  );
  final name = nameCtrl.text.trim();
  final desc = descCtrl.text.trim();
  final rawLines = linesCtrl.text;
  nameCtrl.dispose();
  descCtrl.dispose();
  linesCtrl.dispose();
  if (ok != true || name.isEmpty) return;
  final items = <InspectionChecklistItem>[];
  for (final line in rawLines.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final parts = trimmed.split(':');
    final title = parts.first.trim();
    final keywords = parts.length > 1
        ? parts
              .sublist(1)
              .join(':')
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList()
        : title
              .split(RegExp(r'\s+'))
              .where((w) => w.length >= 3)
              .take(3)
              .toList();
    items.add(InspectionChecklistItem(title: title, keywords: keywords));
  }
  await controller.saveInspectionChecklist(
    name: name,
    description: desc,
    items: items.isEmpty
        ? [InspectionChecklistItem(title: name, keywords: [name])]
        : items,
  );
  if (context.mounted) {
    showSnack(context, 'Чек-лист «$name» сохранён.');
  }
}

class _ChecklistsSection extends StatelessWidget {
  const _ChecklistsSection({
    super.key,
    required this.checklists,
    required this.docs,
    required this.onCreate,
    required this.onDelete,
    required this.onBuildBundle,
  });

  final List<InspectionChecklist> checklists;
  final List<DocumentView> docs;
  final VoidCallback onCreate;
  final Future<void> Function(String id) onDelete;
  final Future<void> Function(List<String> docIds) onBuildBundle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      title: 'Чек-листы проверок',
      subtitle: 'Готовые шаблоны (МЧС, тендер, авто, недвижимость) и ваши чек-листы с автоматической проверкой готовности',
      icon: Icons.checklist_rounded,
      trailing: OutlinedButton.icon(
        onPressed: onCreate,
        icon: const Icon(Icons.add_rounded, size: 17),
        label: const Text('Создать чек-лист'),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final cl in checklists)
            () {
              final eval = cl.evaluate(docs);
              return SizedBox(
                width: 380,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.55,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              cl.name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            '${eval.readinessPercent}%',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: eval.readinessPercent == 100
                                  ? DocRadarColors.trafficOk
                                  : theme.colorScheme.primary,
                            ),
                          ),
                          if (!cl.isBuiltIn)
                            IconButton(
                              tooltip: 'Удалить чек-лист',
                              iconSize: 17,
                              visualDensity: VisualDensity.compact,
                              onPressed: () => onDelete(cl.id),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                        ],
                      ),
                      if (cl.description.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          cl.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: eval.totalCount == 0
                              ? 0
                              : eval.okCount / eval.totalCount,
                          minHeight: 7,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Chip(
                            label: Text('Готово: ${eval.okCount}'),
                            visualDensity: VisualDensity.compact,
                          ),
                          if (eval.overdueCount > 0)
                            Chip(
                              label: Text('Просрочено: ${eval.overdueCount}'),
                              visualDensity: VisualDensity.compact,
                              backgroundColor: DocRadarColors.trafficOverdue
                                  .withValues(alpha: 0.14),
                            ),
                          if (eval.missingCount > 0)
                            Chip(
                              label: Text('Нет: ${eval.missingCount}'),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final item in eval.items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Icon(
                                switch (item.status) {
                                  ChecklistItemStatus.ok =>
                                    Icons.check_circle_rounded,
                                  ChecklistItemStatus.overdue =>
                                    Icons.warning_amber_rounded,
                                  ChecklistItemStatus.missing =>
                                    Icons.radio_button_unchecked_rounded,
                                },
                                size: 15,
                                color: switch (item.status) {
                                  ChecklistItemStatus.ok =>
                                    DocRadarColors.trafficOk,
                                  ChecklistItemStatus.overdue =>
                                    DocRadarColors.trafficOverdue,
                                  ChecklistItemStatus.missing =>
                                    theme.colorScheme.onSurfaceVariant,
                                },
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item.item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          onPressed: eval.matchedDocumentIds.isEmpty
                              ? null
                              : () => onBuildBundle(eval.matchedDocumentIds),
                          icon: const Icon(Icons.folder_zip_outlined, size: 16),
                          label: Text(
                            'Собрать пакет (${eval.matchedDocumentIds.length})',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}
