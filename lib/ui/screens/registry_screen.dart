import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../widgets/common.dart';
import '../widgets/new_document_dialog.dart';

class RegistryScreen extends StatefulWidget {
  const RegistryScreen({super.key, this.initialQuery, this.initialFilter, this.initialDocType});

  final String? initialQuery;
  final String? initialFilter;
  final String? initialDocType;

  @override
  State<RegistryScreen> createState() => _RegistryScreenState();
}

class _RegistryScreenState extends State<RegistryScreen> {
  final _search = TextEditingController();
  late DocumentFilter _filter;
  List<DocumentView> _results = const [];
  Object? _lastViews;
  bool _loading = true;
  bool _grid = false;
  List<SavedPreset> _presets = const [];
  int _loadToken = 0;

  static const _statusChips = [
    TrafficStatus.overdue,
    TrafficStatus.critical,
    TrafficStatus.warning,
    TrafficStatus.inProgress,
    TrafficStatus.ok,
  ];

  static const _sortOptions = <String, String>{
    'urgency': 'По срочности',
    'due': 'По сроку',
    'title': 'По названию',
    'created': 'По дате создания',
    'cost': 'По стоимости',
  };

  @override
  void initState() {
    super.initState();
    final statuses = <TrafficStatus>{};
    final initial = widget.initialFilter;
    if (initial != null && initial.isNotEmpty) {
      final match = TrafficStatus.values.where((s) => s.dbValue == initial);
      if (match.isNotEmpty) statuses.add(match.first);
    }
    _filter = DocumentFilter(
      query: widget.initialQuery ?? '',
      statuses: statuses,
      docType: (widget.initialDocType ?? '').isEmpty ? null : widget.initialDocType,
      includeDone: statuses.contains(TrafficStatus.done),
      includeArchived: statuses.contains(TrafficStatus.archived),
    );
    _search.text = _filter.query;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.of(context);
    if (!identical(_lastViews, controller.views)) {
      _lastViews = controller.views;
      unawaited(_applyFilter());
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _applyFilter() async {
    final controller = AppScope.read(context);
    final token = ++_loadToken;
    try {
      final res = await controller.repo.filterViews(controller.views, _filter);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _results = res;
        _loading = false;
      });
    } catch (_) {
      if (mounted && token == _loadToken) setState(() => _loading = false);
    }
  }

  Future<void> _loadPresets() async {
    try {
      final list = await AppScope.read(context).repo.savedPresets('registry');
      if (mounted) setState(() => _presets = list);
    } catch (_) {}
  }

  void _update(DocumentFilter next) {
    setState(() => _filter = next);
    unawaited(_applyFilter());
  }

  void _toggleStatus(TrafficStatus status) {
    final next = {..._filter.statuses};
    if (!next.remove(status)) next.add(status);
    _update(_filter.copyWith(
      statuses: next,
      includeDone: next.contains(TrafficStatus.done),
      includeArchived: next.contains(TrafficStatus.archived),
    ));
  }

  Map<String, dynamic> _configFromFilter(DocumentFilter f) => {
        'query': f.query,
        'statuses': f.statuses.map((s) => s.dbValue).toList(),
        'category': f.category,
        'docType': f.docType,
        'workspaceId': f.workspaceId,
        'tagId': f.tagId,
        'owner': f.owner,
        'includeDone': f.includeDone,
        'includeArchived': f.includeArchived,
        'onlyWithDeadline': f.onlyWithDeadline,
        'sort': f.sort,
      };

  void _applyPreset(SavedPreset preset) {
    try {
      final map = (jsonDecode(preset.configJson) as Map).cast<String, dynamic>();
      final statuses = <TrafficStatus>{};
      for (final raw in (map['statuses'] as List? ?? const [])) {
        final match = TrafficStatus.values.where((s) => s.dbValue == raw.toString());
        if (match.isNotEmpty) statuses.add(match.first);
      }
      final next = DocumentFilter(
        query: (map['query'] ?? '').toString(),
        statuses: statuses,
        category: map['category'] as String?,
        docType: map['docType'] as String?,
        workspaceId: map['workspaceId'] as String?,
        tagId: map['tagId'] as String?,
        owner: map['owner'] as String?,
        includeDone: map['includeDone'] == true || statuses.contains(TrafficStatus.done),
        includeArchived: map['includeArchived'] == true || statuses.contains(TrafficStatus.archived),
        onlyWithDeadline: map['onlyWithDeadline'] == true,
        sort: (map['sort'] ?? 'urgency').toString(),
      );
      _search.text = next.query;
      _update(next);
    } catch (_) {
      if (mounted) showSnack(context, 'Не удалось применить сохранённый фильтр.', error: true);
    }
  }

  Future<void> _savePreset() async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить фильтр'),
        content: SizedBox(
          width: 360,
          child: TextField(controller: nameCtrl, autofocus: true, decoration: const InputDecoration(labelText: 'Название фильтра', hintText: 'Например, «Предписания к исполнению»')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()), child: const Text('Сохранить')),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await AppScope.read(context).repo.savePreset('registry', name, _configFromFilter(_filter));
      await _loadPresets();
      if (mounted) showSnack(context, 'Фильтр «$name» сохранён.');
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось сохранить фильтр: $e', error: true);
    }
  }

  Future<void> _deletePreset(SavedPreset preset) async {
    await AppScope.read(context).repo.deletePreset(preset.id);
    await _loadPresets();
  }

  Future<void> _newDocument() async {
    final view = await showNewDocumentDialog(context);
    if (view != null && mounted) {
      await AppScope.read(context).refresh();
      if (mounted) context.go('/doc/${view.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final repo = controller.repo;
    final views = controller.views.where((v) => !v.isInbox).toList();
    final categories = {for (final v in views) if ((v.doc.category ?? '').trim().isNotEmpty) v.doc.category!.trim()}.toList()..sort();
    final owners = {for (final v in views) if ((v.doc.ownerName ?? '').trim().isNotEmpty) v.doc.ownerName!.trim()}.toList()..sort();

    // Load presets lazily once the controller is available.
    if (_presets.isEmpty && !_presetsRequested) {
      _presetsRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPresets());
    }

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final pad = wide ? 28.0 : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 32),
        children: [
          PageHeader(
            title: 'Реестр документов',
            subtitle: 'Найдено: ${_results.length} из ${views.length} · всего в реестре ${views.length}',
            actions: [
              OutlinedButton.icon(onPressed: () => context.go('/inbox'), icon: const Icon(Icons.file_upload_outlined, size: 18), label: const Text('Импорт')),
              FilledButton.icon(onPressed: _newDocument, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Новый документ')),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        labelText: 'Поиск по названию, номеру, органу, владельцу, тегам и тексту OCR',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Очистить',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _search.clear();
                                  _update(_filter.copyWith(query: ''));
                                },
                              ),
                      ),
                      onChanged: (v) => _update(_filter.copyWith(query: v)),
                    ),
                  ),
                  if (wide) ...[
                    const SizedBox(width: 10),
                    IconButton.filledTonal(
                      tooltip: _grid ? 'Показать списком' : 'Показать плиткой',
                      onPressed: () => setState(() => _grid = !_grid),
                      icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded),
                    ),
                  ],
                ]),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final s in _statusChips)
                      FilterChip(
                        selected: _filter.statuses.contains(s),
                        onSelected: (_) => _toggleStatus(s),
                        avatar: Icon(Icons.circle, size: 10, color: s.color),
                        label: Text(s.shortLabelRu),
                      ),
                    FilterChip(
                      selected: _filter.statuses.contains(TrafficStatus.done) || _filter.includeDone,
                      onSelected: (v) => _update(_filter.copyWith(
                        includeDone: v,
                        statuses: v ? {..._filter.statuses, TrafficStatus.done} : ({..._filter.statuses}..remove(TrafficStatus.done)),
                      )),
                      avatar: Icon(Icons.task_alt_rounded, size: 14, color: TrafficStatus.done.color),
                      label: const Text('Исполненные'),
                    ),
                    FilterChip(
                      selected: _filter.statuses.contains(TrafficStatus.archived) || _filter.includeArchived,
                      onSelected: (v) => _update(_filter.copyWith(
                        includeArchived: v,
                        statuses: v ? {..._filter.statuses, TrafficStatus.archived} : ({..._filter.statuses}..remove(TrafficStatus.archived)),
                      )),
                      avatar: Icon(Icons.archive_outlined, size: 14, color: TrafficStatus.archived.color),
                      label: const Text('Архив'),
                    ),
                    FilterChip(
                      selected: _filter.onlyWithDeadline,
                      onSelected: (v) => _update(_filter.copyWith(onlyWithDeadline: v)),
                      avatar: const Icon(Icons.event_rounded, size: 14),
                      label: const Text('Только со сроком'),
                    ),
                    if (_filter.activeFiltersCount > 0)
                      ActionChip(
                        avatar: const Icon(Icons.filter_alt_off_rounded, size: 15),
                        label: const Text('Сбросить'),
                        onPressed: () {
                          _search.clear();
                          _update(DocumentFilter(sort: _filter.sort));
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _FilterDropdown<String>(
                      width: 220,
                      label: 'Тип документа',
                      value: _filter.docType,
                      items: docTypeOptions.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: (v) => _update(_filter.copyWith(docType: v)),
                    ),
                    _FilterDropdown<String>(
                      width: 190,
                      label: 'Категория',
                      value: categories.contains(_filter.category) ? _filter.category : null,
                      items: [for (final c in categories) DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => _update(_filter.copyWith(category: v)),
                    ),
                    _FilterDropdown<String>(
                      width: 190,
                      label: 'Рабочее пространство',
                      value: controller.workspaces.any((w) => w.id == _filter.workspaceId) ? _filter.workspaceId : null,
                      items: [for (final w in controller.workspaces) DropdownMenuItem(value: w.id, child: Text(w.name, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => _update(_filter.copyWith(workspaceId: v)),
                    ),
                    _FilterDropdown<String>(
                      width: 180,
                      label: 'Владелец',
                      value: owners.contains(_filter.owner) ? _filter.owner : null,
                      items: [for (final o in owners) DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => _update(_filter.copyWith(owner: v)),
                    ),
                    _FilterDropdown<String>(
                      width: 190,
                      label: 'Сортировка',
                      value: _filter.sort,
                      items: _sortOptions.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                      onChanged: (v) => _update(_filter.copyWith(sort: v ?? 'urgency')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _savePreset,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                      label: const Text('Сохранить фильтр'),
                    ),
                  ],
                ),
                if (_presets.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in _presets)
                        InputChip(
                          avatar: const Icon(Icons.bookmark_rounded, size: 15),
                          label: Text(p.name),
                          onPressed: () => _applyPreset(p),
                          deleteIcon: const Icon(Icons.close_rounded, size: 15),
                          onDeleted: () => _deletePreset(p),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: CircularProgressIndicator()))
          else if (_results.isEmpty)
            SectionCard(
              child: EmptyState(
                icon: Icons.inventory_2_outlined,
                title: views.isEmpty ? 'Реестр пока пуст' : 'Ничего не найдено',
                message: views.isEmpty
                    ? 'Создайте документ вручную или загрузите сканы во «Входящие» — DocRadar распознает реквизиты и сроки офлайн.'
                    : 'Попробуйте изменить запрос или сбросить часть фильтров.',
                action: views.isEmpty
                    ? FilledButton.icon(onPressed: _newDocument, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Создать документ'))
                    : OutlinedButton.icon(
                        onPressed: () {
                          _search.clear();
                          _update(DocumentFilter(sort: _filter.sort));
                        },
                        icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                        label: const Text('Сбросить фильтры'),
                      ),
              ),
            )
          else if (_grid && wide)
            LayoutBuilder(builder: (context, c) {
              final cols = c.maxWidth >= 1200 ? 3 : 2;
              final w = (c.maxWidth - (cols - 1) * 14) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [for (final v in _results) SizedBox(width: w, child: _DocTile(view: v, onTap: () => context.go('/doc/${v.id}')))],
              );
            })
          else
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < _results.length; i++) ...[
                    _DocListRow(view: _results[i], onTap: () => context.go('/doc/${_results[i].id}'), today: repo.today),
                    if (i < _results.length - 1) const Divider(height: 1),
                  ],
                ],
              ),
            ),
          if (!wide && _results.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Подсказка: откройте карточку, чтобы изменить срок, вложения и статус.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ],
      );
    });
  }

  bool _presetsRequested = false;
}

class _FilterDropdown<T> extends StatelessWidget {
  const _FilterDropdown({required this.width, required this.label, required this.value, required this.items, required this.onChanged});
  final double width;
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T?>(
            value: value,
            isExpanded: true,
            isDense: true,
            hint: Text('Любой', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            items: [
              ...items,
              DropdownMenuItem<T?>(value: null, child: Text('Любой', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

class _DocListRow extends StatelessWidget {
  const _DocListRow({required this.view, required this.onTap, required this.today});
  final DocumentView view;
  final VoidCallback onTap;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    final meta = [
      v.docTypeRu,
      if ((v.doc.docNumber ?? '').isNotEmpty) '№ ${v.doc.docNumber}',
      if ((v.doc.ownerName ?? '').trim().isNotEmpty) v.doc.ownerName!.trim(),
      if ((v.doc.category ?? '').trim().isNotEmpty) v.categoryLabel,
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            SoftIcon(icon: docTypeIconData(v.doc.docType), color: v.status.color, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontSize: 14.5)),
                  const SizedBox(height: 3),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  if (v.tags.isNotEmpty || v.attachments.isNotEmpty || v.actionItems.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if (v.attachments.isNotEmpty) _metaPill(theme, Icons.attach_file_rounded, '${v.attachments.length}'),
                      if (v.doc.docType == 'prescription' && v.actionItems.isNotEmpty) _metaPill(theme, Icons.checklist_rounded, '${v.doneActionItems}/${v.actionItems.where((a) => a.isDeleted == 0).length}'),
                      for (final t in v.tags.take(3)) _tag(theme, t.name),
                    ]),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StatusPill(status: v.status, compact: true),
                const SizedBox(height: 5),
                SizedBox(
                  width: 150,
                  child: Text(deadlineSummary(v), textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.25)),
                ),
              ],
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6), size: 20),
          ],
        ),
      ),
    );
  }

  Widget _metaPill(ThemeData theme, IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 12, color: theme.colorScheme.onSurfaceVariant), const SizedBox(width: 3), Text(text, style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700))]),
      );

  Widget _tag(ThemeData theme, String name) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6)),
        child: Text('#$name', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600)),
      );
}

class _DocTile extends StatelessWidget {
  const _DocTile({required this.view, required this.onTap});
  final DocumentView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                SoftIcon(icon: docTypeIconData(v.doc.docType), color: v.status.color, size: 40),
                const Spacer(),
                StatusPill(status: v.status, compact: true),
              ]),
              const SizedBox(height: 12),
              Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontSize: 15, height: 1.25)),
              const SizedBox(height: 4),
              Text('${v.docTypeRu} · ${v.categoryLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 10),
              Row(children: [
                Icon(Icons.schedule_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 5),
                Expanded(child: Text(deadlineSummary(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                if (v.attachments.isNotEmpty) _chip(theme, Icons.attach_file_rounded, '${v.attachments.length} ф.'),
                if (v.totalPages > 0) _chip(theme, Icons.description_outlined, '${v.totalPages} с.'),
                if (v.doc.estimatedCost != null) _chip(theme, Icons.payments_outlined, formatMoney(v.doc.estimatedCost)),
                const Spacer(),
                if (v.daysLeft != 0 && v.status.isActive && !v.traffic.perpetual)
                  Text(v.daysLeft > 0 ? '${v.daysLeft} ${pluralRu(v.daysLeft, 'день', 'дня', 'дней')}' : 'просрочен', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: v.status.color)),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(ThemeData theme, IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 3),
          Text(text, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      );
}
