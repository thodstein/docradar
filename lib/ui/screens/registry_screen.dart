import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/database/app_database.dart';
import '../../core/documents/smart_renamer.dart';
import '../../core/pdf/qr_label_builder.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../services/report_service.dart';
import '../widgets/common.dart';
import '../widgets/document_files.dart';
import '../widgets/new_document_dialog.dart';
import '../widgets/pickers.dart';
import '../widgets/step_up_auth.dart';
import '../widgets/tag_chip.dart';

class RegistryScreen extends StatefulWidget {
  const RegistryScreen({
    super.key,
    this.initialQuery,
    this.initialFilter,
    this.initialDocType,
    this.initialCostWindowDays,
  });

  final String? initialQuery;
  final String? initialFilter;
  final String? initialDocType;
  final int? initialCostWindowDays;

  @override
  State<RegistryScreen> createState() => _RegistryScreenState();
}

class _ColDef {
  const _ColDef(this.key, this.label, this.width);
  final String key;
  final String label;
  final double width;
}

const _allColumns = <_ColDef>[
  _ColDef('status', 'Светофор', 112),
  _ColDef('daysLeft', 'Осталось', 112),
  _ColDef('window', 'Окно подачи', 108),
  _ColDef('type', 'Тип', 150),
  _ColDef('title', 'Название', 250),
  _ColDef('number', '№ документа', 118),
  _ColDef('issueDate', 'Дата выдачи', 102),
  _ColDef('dueDate', 'Срок до', 102),
  _ColDef('owner', 'Владелец / ответствен.', 140),
  _ColDef('issuer', 'Орган / контрагент', 150),
  _ColDef('category', 'Категория', 130),
  _ColDef('location', 'Место оригинала', 130),
  _ColDef('cost', 'Бюджет', 96),
  _ColDef('tags', 'Теги', 150),
  _ColDef('files', 'Файлы', 64),
];

const _defaultColumnKeys = [
  'status',
  'title',
  'type',
  'number',
  'dueDate',
  'owner',
  'category',
  'files',
];

class _BuiltInView {
  const _BuiltInView(
    this.id,
    this.label,
    this.icon, {
    this.statuses = const {},
    this.includeDone = false,
    this.includeArchived = false,
  });
  final String id;
  final String label;
  final IconData icon;
  final Set<TrafficStatus> statuses;
  final bool includeDone;
  final bool includeArchived;
}

const _builtInViews = <_BuiltInView>[
  _BuiltInView('all', 'Все документы', Icons.inventory_2_outlined),
  _BuiltInView(
    'overdue',
    'Просрочено',
    Icons.error_outline_rounded,
    statuses: {TrafficStatus.overdue},
  ),
  _BuiltInView(
    'soon',
    'Критично и скоро',
    Icons.warning_amber_rounded,
    statuses: {TrafficStatus.critical, TrafficStatus.warning},
  ),
  _BuiltInView(
    'progress',
    'В работе',
    Icons.hourglass_top_rounded,
    statuses: {TrafficStatus.inProgress},
  ),
  _BuiltInView(
    'ok',
    'В норме',
    Icons.check_circle_outline_rounded,
    statuses: {TrafficStatus.ok},
  ),
  _BuiltInView(
    'done',
    'Исполненные',
    Icons.task_alt_rounded,
    statuses: {TrafficStatus.done},
    includeDone: true,
  ),
  _BuiltInView(
    'archived',
    'Архив',
    Icons.archive_outlined,
    statuses: {TrafficStatus.archived},
    includeArchived: true,
  ),
];

class _RowGroup {
  const _RowGroup({this.title, this.color, required this.rows});
  final String? title;
  final Color? color;
  final List<DocumentView> rows;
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
  bool _presetsRequested = false;
  bool _prefsLoaded = false;
  String _lastLockSignature = '';

  String _mode = 'docs'; // docs | items
  String _itemFilter = 'open'; // open | overdue | done | all
  String _activeViewId = 'all';
  Set<String> _columns = _defaultColumnKeys.toSet();
  String _groupBy = 'none';
  final Set<String> _selected = <String>{};
  String? _previewId;
  Timer? _searchDebounce;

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

  static const _groupOptions = <String, String>{
    'none': 'Без группировки',
    'status': 'По статусу',
    'category': 'По категории',
    'workspace': 'По пространству',
    'owner': 'По владельцу',
  };

  @override
  void initState() {
    super.initState();
    _filter = _filterFromWidget();
    _activeViewId = _initialViewId();
    _search.text = _filter.query;
  }

  @override
  void didUpdateWidget(covariant RegistryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery ||
        oldWidget.initialFilter != widget.initialFilter ||
        oldWidget.initialDocType != widget.initialDocType) {
      _cancelSearchDebounce();
      _filter = _filterFromWidget();
      _activeViewId = _initialViewId();
      _search.text = _filter.query;
      unawaited(_applyFilter());
    }
  }

  String _initialViewId() {
    final initial = widget.initialFilter;
    return (initial != null && initial.isNotEmpty) ? 'custom' : 'all';
  }

  DocumentFilter _filterFromWidget() {
    final statuses = <TrafficStatus>{};
    final initial = widget.initialFilter;
    if (initial != null && initial.isNotEmpty) {
      if (initial == 'urgent') {
        statuses.addAll(const [
          TrafficStatus.overdue,
          TrafficStatus.critical,
          TrafficStatus.warning,
        ]);
      } else {
        final match = TrafficStatus.values.where((s) => s.dbValue == initial);
        if (match.isNotEmpty) statuses.add(match.first);
      }
    }
    return DocumentFilter(
      query: widget.initialQuery ?? '',
      statuses: statuses,
      docType: (widget.initialDocType ?? '').isEmpty
          ? null
          : widget.initialDocType,
      costWindowDays: widget.initialCostWindowDays,
      includeDone: statuses.contains(TrafficStatus.done),
      includeArchived: statuses.contains(TrafficStatus.archived),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.of(context);
    if (!_prefsLoaded) {
      _prefsLoaded = true;
      final saved = controller.settings.registryColumns;
      final keys = saved
          .where((k) => _allColumns.any((c) => c.key == k))
          .toList();
      _columns = (keys.isEmpty ? _defaultColumnKeys : keys).toSet();
      if (_groupOptions.containsKey(controller.settings.registryGroupBy)) {
        _groupBy = controller.settings.registryGroupBy;
      }
    }
    final lockSignature = controller.lockedPrivateWorkspaces
        .map((w) => w.id)
        .join('|');
    if (!identical(_lastViews, controller.views) ||
        lockSignature != _lastLockSignature) {
      _lastViews = controller.views;
      _lastLockSignature = lockSignature;
      unawaited(_applyFilter());
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _cancelSearchDebounce() {
    _searchDebounce?.cancel();
    _searchDebounce = null;
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      _update(_filter.copyWith(query: value));
    });
  }

  Future<void> _applyFilter() async {
    final controller = AppScope.read(context);
    final token = ++_loadToken;
    try {
      final res = await controller.repo.filterViews(
        controller.visibleViews,
        _filter,
      );
      if (!mounted || token != _loadToken) return;
      setState(() {
        _results = res;
        _loading = false;
        _selected.removeWhere((id) => !res.any((v) => v.id == id));
      });
    } catch (_) {
      if (mounted && token == _loadToken) setState(() => _loading = false);
    }
  }

  Future<void> _loadPresets() async {
    try {
      final list = await AppScope.read(context).repo
          .savedPresets('view_filter');
      if (mounted) setState(() => _presets = list);
    } catch (_) {}
  }

  void _update(DocumentFilter next, {bool manual = true}) {
    setState(() {
      _filter = next;
      if (manual) _activeViewId = 'custom';
    });
    unawaited(_applyFilter());
  }

  void _applyBuiltIn(_BuiltInView v) {
    _cancelSearchDebounce();
    _search.text = '';
    setState(() => _activeViewId = v.id);
    _update(
      DocumentFilter(
        statuses: v.statuses,
        includeDone: v.includeDone || v.statuses.contains(TrafficStatus.done),
        includeArchived:
            v.includeArchived || v.statuses.contains(TrafficStatus.archived),
        sort: _filter.sort,
      ),
      manual: false,
    );
  }

  void _toggleStatus(TrafficStatus status) {
    final next = {..._filter.statuses};
    if (!next.remove(status)) next.add(status);
    _update(
      _filter.copyWith(
        statuses: next,
        includeDone: next.contains(TrafficStatus.done),
        includeArchived: next.contains(TrafficStatus.archived),
      ),
    );
  }

  void _resetFilters() {
    _cancelSearchDebounce();
    _search.clear();
    setState(() => _activeViewId = 'all');
    _update(DocumentFilter(sort: _filter.sort), manual: false);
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
    _cancelSearchDebounce();
    try {
      final map = (jsonDecode(preset.configJson) as Map)
          .cast<String, dynamic>();
      final statuses = <TrafficStatus>{};
      for (final raw in (map['statuses'] as List? ?? const [])) {
        final match = TrafficStatus.values.where(
          (s) => s.dbValue == raw.toString(),
        );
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
        includeDone:
            map['includeDone'] == true || statuses.contains(TrafficStatus.done),
        includeArchived:
            map['includeArchived'] == true ||
            statuses.contains(TrafficStatus.archived),
        onlyWithDeadline: map['onlyWithDeadline'] == true,
        sort: (map['sort'] ?? 'urgency').toString(),
      );
      _search.text = next.query;
      setState(() {
        _mode = 'docs';
        _activeViewId = 'preset:${preset.id}';
      });
      _update(next, manual: false);
    } catch (_) {
      if (mounted)
        showSnack(
          context,
          'Не удалось применить сохранённый фильтр.',
          error: true,
        );
    }
  }

  Future<void> _savePreset() async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить представление'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Название представления',
              hintText: 'Например, «Предписания к исполнению»',
            ),
          ),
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
      final p = await AppScope.read(context).repo
          .savePreset('view_filter', name, _configFromFilter(_filter));
      setState(() => _activeViewId = 'preset:${p.id}');
      await _loadPresets();
      if (mounted) showSnack(context, 'Представление «$name» сохранено.');
    } catch (e) {
      if (mounted)
        showSnack(
          context,
          'Не удалось сохранить представление: $e',
          error: true,
        );
    }
  }

  Future<void> _deletePreset(SavedPreset preset) async {
    await AppScope.read(context).repo.deletePreset(preset.id);
    if (_activeViewId == 'preset:${preset.id}') _activeViewId = 'custom';
    await _loadPresets();
  }

  Future<void> _newDocument() async {
    final view = await showNewDocumentDialog(context);
    if (view != null && mounted) {
      await AppScope.read(context).refresh();
      if (mounted) context.go('/doc/${view.id}');
    }
  }

  String _stamp() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}';
  }

  Future<void> _exportResults(String kind) async {
    final controller = AppScope.read(context);
    final rows = ReportService.rowsFromViews(_results);
    if (rows.isEmpty) {
      showSnack(
        context,
        'Нет строк для экспорта — измените фильтр.',
        error: true,
      );
      return;
    }
    try {
      if (kind == 'xlsx') {
        final bytes = controller.buildReportXlsx(rows);
        final ok = await saveBytesInteractive(
          fileName: 'DocRadar_реестр_${_stamp()}.xlsx',
          bytes: bytes,
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          dialogTitle: 'Сохранить отчёт Excel',
        );
        if (ok && mounted)
          showSnack(context, 'XLSX сохранён (строк: ${rows.length}).');
      } else if (kind == 'pdf') {
        final bytes = await controller.buildReportPdf(
          rows,
          title: 'Реестр документов DocRadar',
          subtitle:
              'Сформировано ${formatDateLongRu(DateTime.now())} · документов: ${rows.length}',
        );
        final ok = await saveBytesInteractive(
          fileName: 'DocRadar_реестр_${_stamp()}.pdf',
          bytes: bytes,
          mimeType: 'application/pdf',
          dialogTitle: 'Сохранить отчёт PDF',
        );
        if (ok && mounted)
          showSnack(context, 'PDF сохранён (строк: ${rows.length}).');
      } else if (kind == 'ics') {
        final content = controller.buildReportIcs(
          rows,
          reminderDaysBefore: controller.settings.reminderDaysBefore,
        );
        final events = content.split('BEGIN:VEVENT').length - 1;
        final ok = await saveBytesInteractive(
          fileName: 'DocRadar_сроки_${_stamp()}.ics',
          bytes: utf8.encode(content),
          mimeType: 'text/calendar',
          dialogTitle: 'Сохранить календарь ICS',
        );
        if (ok && mounted)
          showSnack(context, 'ICS сохранён (событий: $events).');
      }
    } catch (e) {
      if (mounted)
        showSnack(
          context,
          'Экспорт не выполнен: ${e.toString().replaceFirst('Exception: ', '')}',
          error: true,
        );
    }
  }

  Future<String?> _promptText({
    required String title,
    required String label,
    String initial = '',
    String? hint,
  }) async {
    final ctrl = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(labelText: label, hintText: hint),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Применить'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _runBulk(
    String okMessage,
    Future<void> Function(AppController controller, List<DocumentView> docs)
    action,
  ) async {
    final controller = AppScope.read(context);
    final docs = _selectedViews;
    if (docs.isEmpty) return;
    try {
      await action(controller, docs);
      await controller.refresh();
      if (mounted) {
        setState(_selected.clear);
        showSnack(context, okMessage);
      }
    } catch (e) {
      if (mounted)
        showSnack(context, 'Массовая операция не выполнена: $e', error: true);
    }
  }

  List<DocumentView> get _selectedViews =>
      _results.where((v) => _selected.contains(v.id)).toList();

  Future<void> _bulkAddTag() async {
    final name = await _promptText(
      title: 'Добавить тег',
      label: 'Название тега',
      hint: 'например, срочно',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final tag = name.trim();
    final count = _selected.length;
    await _runBulk('Тег «$tag» добавлен · документов: $count', (
      controller,
      docs,
    ) async {
      for (final v in docs) {
        final names = {...v.tags.map((t) => t.name), tag};
        await controller.repo.setDocumentTags(v.id, names);
      }
    });
  }

  Future<void> _bulkRemoveTag() async {
    final available = <String>{};
    for (final v in _selectedViews) {
      available.addAll(v.tags.map((t) => t.name));
    }
    final sorted = available.toList()..sort();
    if (sorted.isEmpty) {
      showSnack(context, 'У выбранных документов нет тегов.', error: true);
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Удалить тег у выбранных'),
        children: [
          for (final t in sorted)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Row(
                children: [
                  const Icon(Icons.sell_outlined, size: 16),
                  const SizedBox(width: 8),
                  Text('#$t'),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final count = _selected.length;
    await _runBulk('Тег «$picked» удалён · документов: $count', (
      controller,
      docs,
    ) async {
      for (final v in docs) {
        if (!v.tags.any((t) => t.name == picked)) continue;
        final names = v.tags.map((t) => t.name).where((n) => n != picked);
        await controller.repo.setDocumentTags(v.id, names);
      }
    });
  }

  Future<void> _bulkCategory() async {
    final value = await _promptText(
      title: 'Сменить категорию',
      label: 'Категория',
      hint: 'Оставьте пустым, чтобы снять категорию',
    );
    if (value == null || !mounted) return;
    final category = value.trim();
    final count = _selected.length;
    await _runBulk(
      category.isEmpty
          ? 'Категория снята · документов: $count'
          : 'Категория «$category» установлена · документов: $count',
      (controller, docs) async {
        for (final v in docs) {
          await controller.repo.updateDocument(
            v.id,
            controller.repo.draftFromView(v).copyWith(category: category),
          );
        }
      },
    );
  }

  Future<void> _bulkWorkspace() async {
    final controller = AppScope.read(context);
    final workspaces = controller.workspaces;
    if (workspaces.isEmpty) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Перенести в пространство'),
        children: [
          for (final w in workspaces)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, w.id),
              child: Row(
                children: [
                  Icon(
                    w.isPrivate == 1
                        ? Icons.lock_outline_rounded
                        : Icons.folder_outlined,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Text(w.name),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final ws = workspaces.firstWhere((w) => w.id == picked);
    final count = _selected.length;
    await _runBulk('Документов перенесено в «${ws.name}»: $count', (
      controller,
      docs,
    ) async {
      for (final v in docs) {
        await controller.repo.updateDocument(
          v.id,
          controller.repo.draftFromView(v).copyWith(workspaceId: picked),
        );
      }
    });
  }

  Future<void> _bulkOwner() async {
    final value = await _promptText(
      title: 'Назначить ответственного',
      label: 'Владелец / ответственный',
      hint: 'Оставьте пустым, чтобы снять ответственного',
    );
    if (value == null || !mounted) return;
    final owner = value.trim();
    final count = _selected.length;
    await _runBulk('Ответственный обновлён · документов: $count', (
      controller,
      docs,
    ) async {
      for (final v in docs) {
        await controller.repo.updateDocument(
          v.id,
          controller.repo.draftFromView(v).copyWith(ownerName: owner),
        );
      }
    });
  }

  Future<void> _bulkSmartRename() async {
    final controller = AppScope.read(context);
    final docs = _results.where((v) => _selected.contains(v.id)).toList();
    if (docs.isEmpty) return;
    final tplCtrl = TextEditingController(
      text: SmartRenamer.presets.first.template,
    );
    final applied = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Умное переименование (${docs.length} док.)'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in SmartRenamer.presets)
                        ActionChip(
                          label: Text(
                            preset.label,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              setLocal(() => tplCtrl.text = preset.template),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tplCtrl,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Шаблон',
                      helperText:
                          'Переменные: {year}, {month}, {doc_type}, {issuer}, {doc_number}, {category}, {owner}, {title}',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Предпросмотр (до → после):',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final v in docs.take(5))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '«${v.doc.title}»  →  «${SmartRenamer.format(v, tplCtrl.text)}»',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  if (docs.length > 5)
                    Text(
                      '… и ещё ${docs.length - 5} док.',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, tplCtrl.text.trim()),
              child: const Text('Переименовать'),
            ),
          ],
        ),
      ),
    );
    tplCtrl.dispose();
    if (applied == null || applied.isEmpty || !mounted) return;
    final previousTitles = {for (final v in docs) v.id: v.doc.title};
    for (final v in docs) {
      final next = SmartRenamer.format(v, applied);
      if (next != v.doc.title) {
        await controller.repo.updateDocument(
          v.id,
          controller.repo.draftFromView(v).copyWith(title: next),
        );
      }
    }
    await controller.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Переименовано документов: ${docs.length}'),
        action: SnackBarAction(
          label: 'Отменить',
          onPressed: () async {
            for (final entry in previousTitles.entries) {
              final cur = controller.viewById(entry.key);
              if (cur != null) {
                await controller.repo.updateDocument(
                  cur.id,
                  controller.repo.draftFromView(cur).copyWith(title: entry.value),
                );
              }
            }
            await controller.refresh();
          },
        ),
      ),
    );
  }

  Future<void> _bulkMetaEdit() async {
    final controller = AppScope.read(context);
    final docs = _results.where((v) => _selected.contains(v.id)).toList();
    if (docs.isEmpty) return;
    String? folderId = '__keep__';
    final ownerCtrl = TextEditingController();
    final retentionCtrl = TextEditingController();
    final tagCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Массовая правка (${docs.length} док.)'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: folderId,
                    decoration: const InputDecoration(labelText: 'Папка архива'),
                    items: [
                      const DropdownMenuItem(
                        value: '__keep__',
                        child: Text('Не менять'),
                      ),
                      const DropdownMenuItem(
                        value: '__none__',
                        child: Text('Убрать из папки (Inbox)'),
                      ),
                      for (final f in controller.archiveFolders)
                        DropdownMenuItem(value: f.id, child: Text(f.name)),
                    ],
                    onChanged: (v) => setLocal(() => folderId = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ownerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ответственный (пусто = не менять)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: retentionCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Срок хранения (лет от сегодня, пусто = не менять)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tagCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Добавить тег (пусто = не менять)',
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
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Применить'),
            ),
          ],
        ),
      ),
    );
    final owner = ownerCtrl.text.trim();
    final years = int.tryParse(retentionCtrl.text.trim());
    final tagName = tagCtrl.text.trim();
    ownerCtrl.dispose();
    retentionCtrl.dispose();
    tagCtrl.dispose();
    if (ok != true || !mounted) return;
    await _runBulk('Метаданные обновлены · документов: ${docs.length}', (
      ctrl,
      selectedDocs,
    ) async {
      final now = DateTime.now();
      for (final v in selectedDocs) {
        if (folderId != '__keep__') {
          await ctrl.repo.setDocumentFolder(
            v.id,
            folderId == '__none__' ? null : folderId,
          );
        }
        var draft = ctrl.repo.draftFromView(v);
        var dirty = false;
        if (owner.isNotEmpty) {
          draft = draft.copyWith(ownerName: owner);
          dirty = true;
        }
        if (years != null && years > 0) {
          draft = draft.copyWith(
            retentionUntil: DateTime(now.year + years, now.month, now.day),
          );
          dirty = true;
        }
        if (dirty) {
          await ctrl.repo.updateDocument(v.id, draft);
        }
        if (tagName.isNotEmpty) {
          final existingNames = v.tags.map((t) => t.name.toLowerCase()).toSet();
          if (!existingNames.contains(tagName.toLowerCase())) {
            await ctrl.repo.setDocumentTags(v.id, [
              ...v.tags.map((t) => t.name),
              tagName,
            ]);
          }
        }
      }
    });
  }

  Future<void> _bulkBuffers() async {
    final value = await _promptText(
      title: 'Задать буферы светофора',
      label: 'Пороги в днях через запятую',
      initial: '60, 30, 7, 1',
    );
    if (value == null || !mounted) return;
    final days =
        value
            .split(RegExp(r'[,\s;]+'))
            .map((e) => int.tryParse(e.trim()))
            .whereType<int>()
            .where((e) => e > 0)
            .toList()
          ..sort((a, b) => b.compareTo(a));
    if (days.isEmpty) {
      showSnack(
        context,
        'Укажите хотя бы одно положительное число дней.',
        error: true,
      );
      return;
    }
    final count = _selected.length;
    await _runBulk(
      'Буферы ${days.join(', ')} установлены · документов: $count',
      (controller, docs) async {
        for (final v in docs) {
          await controller.repo.updateDocument(
            v.id,
            controller.repo.draftFromView(v).copyWith(bufferDays: days),
          );
        }
      },
    );
  }

  Future<void> _bulkArchive() async {
    final count = _selected.length;
    await _runBulk('Документов перемещено в архив: $count', (
      controller,
      docs,
    ) async {
      for (final v in docs) {
        await controller.repo.archiveDocument(v.id);
      }
    });
  }

  Future<void> _bulkTrash() async {
    final count = _selected.length;
    final retention = AppScope.read(context).settings.trashRetentionDays;
    final ok = await confirmAction(
      context,
      title: 'Удалить документы в корзину?',
      message:
          'Выбрано документов: $count. ${retention <= 0 ? 'Они будут доступны для восстановления в корзине бессрочно.' : 'Они будут доступны для восстановления в корзине в течение $retention дней.'}',
      confirmLabel: 'В корзину',
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (count > 5) {
      final verified = await requestStepUp(
        context,
        reason:
            'Подтвердите личность для массового удаления более 5 документов',
        title: 'Массовое удаление',
        message:
            'В корзину будет перемещено документов: $count. Подтвердите биометрией или мастер-паролем.',
      );
      if (!verified || !mounted) return;
    }
    await _runBulk('Документов перемещено в корзину: $count', (
      controller,
      docs,
    ) async {
      for (final v in docs) {
        await controller.repo.softDeleteDocument(v.id);
      }
    });
  }

  Future<void> _bulkQrLabels() async {
    final docs = _selectedViews;
    if (docs.isEmpty) return;
    final controller = AppScope.read(context);
    try {
      final labels = <QrLabelData>[
        for (final v in docs)
          QrLabelData(
            uri: controller.docUri(v.id),
            title: v.title,
            subtitle: [
              v.docTypeRu,
              if ((v.doc.docNumber ?? '').trim().isNotEmpty)
                '№ ${v.doc.docNumber!.trim()}',
              if ((v.doc.ownerName ?? '').trim().isNotEmpty)
                v.doc.ownerName!.trim(),
            ].join(' · '),
            deadline: v.effectiveDueDate,
            storageLocation: (v.doc.physicalLocation ?? '').trim(),
          ),
      ];
      final bytes = await controller.buildQrLabelsPdf(labels);
      final ok = await saveBytesInteractive(
        fileName: 'DocRadar_QR_ярлыки_${_stamp()}.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Сохранить QR-ярлыки',
      );
      if (ok && mounted)
        showSnack(context, 'QR-ярлыки сформированы: ${docs.length}.');
    } catch (e) {
      if (mounted)
        showSnack(
          context,
          'Не удалось сформировать QR-ярлыки: $e',
          error: true,
        );
    }
  }

  Future<void> _bulkBundle() async {
    final docs = _selectedViews;
    if (docs.isEmpty) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BundleExportDialog(
        docs: docs,
        redactions: const {},
        initialMode: 'pdf',
      ),
    );
  }

  Future<void> _configureColumns() async {
    final temp = {..._columns};
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Widget tile(String key, String label) => CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: temp.contains(key),
            title: Text(label),
            onChanged: (v) {
              setDialogState(() {
                if (v == true) {
                  temp.add(key);
                } else {
                  temp.remove(key);
                }
              });
            },
          );
          return AlertDialog(
            title: const Text('Колонки таблицы'),
            content: SizedBox(
              width: 340,
              height: 460,
              child: ListView(
                children: [for (final c in _allColumns) tile(c.key, c.label)],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => setDialogState(() {
                  temp
                    ..clear()
                    ..addAll(_defaultColumnKeys);
                }),
                child: const Text('По умолчанию'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: temp.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, Set<String>.from(temp)),
                child: const Text('Применить'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    setState(() => _columns = result);
    final controller = AppScope.read(context);
    final ordered = _allColumns
        .where((c) => result.contains(c.key))
        .map((c) => c.key)
        .toList();
    await controller.updateSettings((s) {
      s.registryColumns = ordered;
      s.registryGroupBy = _groupBy;
    });
  }

  Future<void> _setGroupBy(String next) async {
    setState(() => _groupBy = next);
    final controller = AppScope.read(context);
    final ordered = _allColumns
        .where((c) => _columns.contains(c.key))
        .map((c) => c.key)
        .toList();
    await controller.updateSettings((s) {
      s.registryColumns = ordered;
      s.registryGroupBy = next;
    });
  }

  void _toggleSelect(String id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  void _setPreview(String? id) {
    if (id == null || MediaQuery.sizeOf(context).width >= 900) {
      setState(() => _previewId = id);
      return;
    }
    final views = AppScope.read(context).visibleViews;
    final view = views
        .where((v) => v.id == id)
        .cast<DocumentView?>()
        .firstWhere((_) => true, orElse: () => null);
    if (view == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.78,
        child: SingleChildScrollView(
          child: _PreviewPane(
            view: view,
            onClose: () => Navigator.of(ctx).pop(),
            onOpen: () {
              Navigator.of(ctx).pop();
              _openDoc(view.id);
            },
          ),
        ),
      ),
    );
  }

  void _openDoc(String id) => context.go('/doc/$id');

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final views = controller.visibleViews.where((v) => !v.isInbox).toList();
    final categories = {
      for (final v in views)
        if ((v.doc.category ?? '').trim().isNotEmpty) v.doc.category!.trim(),
    }.toList()..sort();
    final owners = {
      for (final v in views)
        if ((v.doc.ownerName ?? '').trim().isNotEmpty) v.doc.ownerName!.trim(),
    }.toList()..sort();
    final tagNames = <String>{
      for (final v in views)
        for (final t in v.tags) t.name,
    }.toList()..sort();
    final previewView = _previewId == null
        ? null
        : controller.visibleViews
              .where((v) => v.id == _previewId)
              .cast<DocumentView?>()
              .firstWhere((_) => true, orElse: () => null);

    if (_presets.isEmpty && !_presetsRequested) {
      _presetsRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPresets());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final withSidebar = constraints.maxWidth >= 1120;
        final pad = wide ? 28.0 : 16.0;

        final toolbar = _buildFilterCard(
          context,
          controller: controller,
          categories: categories,
          owners: owners,
          tagNames: tagNames,
        );

        final Widget docsBody;
        if (_loading) {
          docsBody = const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          );
        } else if (_results.isEmpty) {
          docsBody = SectionCard(
            child: EmptyState(
              icon: Icons.inventory_2_outlined,
              title: views.isEmpty ? 'Реестр пока пуст' : 'Ничего не найдено',
              message: views.isEmpty
                  ? 'Создайте документ вручную или загрузите сканы во «Входящие» — DocRadar распознает реквизиты и сроки офлайн.'
                  : 'Попробуйте изменить запрос или сбросить часть фильтров.',
              action: views.isEmpty
                  ? FilledButton.icon(
                      onPressed: _newDocument,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Создать документ'),
                    )
                  : OutlinedButton.icon(
                      onPressed: _resetFilters,
                      icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                      label: const Text('Сбросить фильтры'),
                    ),
            ),
          );
        } else if (_grid && wide) {
          docsBody = LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= 1200 ? 3 : 2;
              final w = (c.maxWidth - (cols - 1) * 14) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final v in _results)
                    SizedBox(
                      width: w,
                      child: _DocTile(
                        view: v,
                        selected: _selected.contains(v.id),
                        onSelect: () => _toggleSelect(v.id),
                        onPreview: () => _setPreview(v.id),
                        onTap: () => _openDoc(v.id),
                        onTagTap: (tag) =>
                            _update(_filter.copyWith(tagId: tag.name)),
                      ),
                    ),
                ],
              );
            },
          );
        } else {
          docsBody = _buildDocsList(context, wide: wide);
        }

        final bulkBar = _selected.isNotEmpty ? _buildBulkBar(context) : null;
        final Widget mainColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Реестр документов',
              subtitle: 'Найдено: ${_results.length} из ${views.length}',
              actions: [
                OutlinedButton.icon(
                  onPressed: () => context.go('/inbox'),
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: const Text('Импорт'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Экспорт текущего списка',
                  onSelected: _exportResults,
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(
                      value: 'xlsx',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.table_chart_outlined, size: 18),
                        title: Text('Excel (.xlsx)'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'pdf',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.picture_as_pdf_outlined, size: 18),
                        title: Text('PDF-реестр'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'ics',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.event_available_rounded, size: 18),
                        title: Text('Календарь (.ics)'),
                      ),
                    ),
                  ],
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.ios_share_rounded, size: 17),
                        const SizedBox(width: 6),
                        Text('Экспорт', style: theme.textTheme.labelLarge),
                      ],
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _newDocument,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Новый документ'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 560) {
                  return Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ChoiceChip(
                        selected: _mode == 'docs',
                        onSelected: (_) => setState(() => _mode = 'docs'),
                        avatar: const Icon(
                          Icons.description_outlined,
                          size: 16,
                        ),
                        label: const Text('Документы'),
                      ),
                      ChoiceChip(
                        selected: _mode == 'items',
                        onSelected: (_) => setState(() => _mode = 'items'),
                        avatar: const Icon(Icons.checklist_rounded, size: 16),
                        label: const Text('Пункты предписаний'),
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 'docs',
                          icon: Icon(Icons.description_outlined, size: 17),
                          label: Text('Документы'),
                        ),
                        ButtonSegment(
                          value: 'items',
                          icon: Icon(Icons.checklist_rounded, size: 17),
                          label: Text('Пункты предписаний'),
                        ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (s) =>
                          setState(() => _mode = s.first),
                    ),
                    const Spacer(),
                    if (_mode == 'docs' && wide)
                      IconButton.filledTonal(
                        tooltip: _grid
                            ? 'Показать таблицей'
                            : 'Показать плиткой',
                        onPressed: () => setState(() => _grid = !_grid),
                        icon: Icon(
                          _grid
                              ? Icons.table_rows_rounded
                              : Icons.grid_view_rounded,
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            toolbar,
            const SizedBox(height: 12),
            if (bulkBar != null) ...[bulkBar, const SizedBox(height: 12)],
            if (_mode == 'docs') ...[
              if (withSidebar)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 216,
                      child: _buildViewsPanel(context, presets: _presets),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: docsBody),
                          if (previewView != null) ...[
                            const SizedBox(width: 14),
                            SizedBox(
                              width: 340,
                              child: _PreviewPane(
                                view: previewView,
                                onClose: () => _setPreview(null),
                                onOpen: () => _openDoc(previewView.id),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                if (_presets.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in _presets)
                        InputChip(
                          avatar: const Icon(Icons.bookmark_rounded, size: 15),
                          label: Text(p.name),
                          selected: _activeViewId == 'preset:${p.id}',
                          onPressed: () => _applyPreset(p),
                          deleteIcon: const Icon(Icons.close_rounded, size: 15),
                          onDeleted: () => _deletePreset(p),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                docsBody,
                if (previewView != null && wide) ...[
                  const SizedBox(height: 12),
                  _PreviewPane(
                    view: previewView,
                    onClose: () => _setPreview(null),
                    onOpen: () => _openDoc(previewView.id),
                  ),
                ],
              ],
            ] else
              _buildItemsList(context, views: views),
            if (!wide && _results.isNotEmpty && _mode == 'docs') ...[
              const SizedBox(height: 8),
              Text(
                'Подсказка: откройте карточку, чтобы изменить срок, вложения и статус.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        );

        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 32),
          children: [mainColumn],
        );
      },
    );
  }

  Widget _buildFilterCard(
    BuildContext context, {
    required AppController controller,
    required List<String> categories,
    required List<String> owners,
    required List<String> tagNames,
  }) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final effectiveTag = tagNames.contains(_filter.tagId)
        ? _filter.tagId
        : null;
    if (_mode == 'items') {
      return SectionCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _searchField(),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in const {
                  'open': 'Открытые',
                  'overdue': 'Просроченные',
                  'done': 'Исполненные',
                  'all': 'Все',
                }.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _itemFilter == e.key,
                    onSelected: (_) => setState(() => _itemFilter = e.key),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return SectionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _searchField(),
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
                selected:
                    _filter.statuses.contains(TrafficStatus.done) ||
                    _filter.includeDone,
                onSelected: (v) => _update(
                  _filter.copyWith(
                    includeDone: v,
                    statuses: v
                        ? {..._filter.statuses, TrafficStatus.done}
                        : ({..._filter.statuses}..remove(TrafficStatus.done)),
                  ),
                ),
                avatar: Icon(
                  Icons.task_alt_rounded,
                  size: 14,
                  color: TrafficStatus.done.color,
                ),
                label: const Text('Исполненные'),
              ),
              FilterChip(
                selected:
                    _filter.statuses.contains(TrafficStatus.archived) ||
                    _filter.includeArchived,
                onSelected: (v) => _update(
                  _filter.copyWith(
                    includeArchived: v,
                    statuses: v
                        ? {..._filter.statuses, TrafficStatus.archived}
                        : ({..._filter.statuses}
                            ..remove(TrafficStatus.archived)),
                  ),
                ),
                avatar: Icon(
                  Icons.archive_outlined,
                  size: 14,
                  color: TrafficStatus.archived.color,
                ),
                label: const Text('Архив'),
              ),
              FilterChip(
                selected: _filter.onlyWithDeadline,
                onSelected: (v) =>
                    _update(_filter.copyWith(onlyWithDeadline: v)),
                avatar: const Icon(Icons.event_rounded, size: 14),
                label: const Text('Только со сроком'),
              ),
              if (_filter.costWindowDays != null)
                FilterChip(
                  selected: true,
                  onSelected: (_) =>
                      _update(_filter.copyWith(costWindowDays: null)),
                  avatar: const Icon(Icons.payments_outlined, size: 14),
                  label: Text(
                    'Расходы ≤ ${_filter.costWindowDays} дн. (снять)',
                  ),
                ),
              if (_filter.activeFiltersCount > 0)
                ActionChip(
                  avatar: const Icon(Icons.filter_alt_off_rounded, size: 15),
                  label: const Text('Сбросить'),
                  onPressed: _resetFilters,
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
                width: 200,
                label: 'Тип документа',
                value: _filter.docType,
                items: docTypeOptions.entries
                    .map(
                      (e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) => _update(_filter.copyWith(docType: v)),
              ),
              _FilterDropdown<String>(
                width: 170,
                label: 'Категория',
                value: categories.contains(_filter.category)
                    ? _filter.category
                    : null,
                items: [
                  for (final c in categories)
                    DropdownMenuItem(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _update(_filter.copyWith(category: v)),
              ),
              _FilterDropdown<String>(
                width: 170,
                label: 'Рабочее пространство',
                value:
                    controller.workspaces.any(
                      (w) => w.id == _filter.workspaceId,
                    )
                    ? _filter.workspaceId
                    : null,
                items: [
                  for (final w in controller.workspaces)
                    DropdownMenuItem(
                      value: w.id,
                      child: Text(w.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _update(_filter.copyWith(workspaceId: v)),
              ),
              _FilterDropdown<String>(
                width: 160,
                label: 'Владелец',
                value: owners.contains(_filter.owner) ? _filter.owner : null,
                items: [
                  for (final o in owners)
                    DropdownMenuItem(
                      value: o,
                      child: Text(o, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _update(_filter.copyWith(owner: v)),
              ),
              _FilterDropdown<String>(
                width: 160,
                label: 'Тег',
                value: effectiveTag,
                items: [
                  for (final t in tagNames)
                    DropdownMenuItem(
                      value: t,
                      child: Text('#$t', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _update(_filter.copyWith(tagId: v)),
              ),
              _FilterDropdown<String>(
                width: 160,
                label: 'Сортировка',
                value: _filter.sort,
                items: _sortOptions.entries
                    .map(
                      (e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                    )
                    .toList(),
                onChanged: (v) =>
                    _update(_filter.copyWith(sort: v ?? 'urgency')),
              ),
              if (_mode == 'docs') ...[
                _FilterDropdown<String>(
                  width: 175,
                  label: 'Группировка',
                  value: _groupBy,
                  alwaysNonNull: true,
                  items: _groupOptions.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => _setGroupBy(v ?? 'none'),
                ),
                if (wide)
                  OutlinedButton.icon(
                    onPressed: _configureColumns,
                    icon: const Icon(Icons.view_column_outlined, size: 17),
                    label: const Text('Колонки'),
                  ),
                OutlinedButton.icon(
                  onPressed: _savePreset,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                  label: const Text('Сохранить представление'),
                ),
              ],
            ],
          ),
          if (!wide && _mode == 'docs' && _presets.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _presets)
                  InputChip(
                    avatar: const Icon(Icons.bookmark_rounded, size: 15),
                    label: Text(p.name),
                    selected: _activeViewId == 'preset:${p.id}',
                    onPressed: () => _applyPreset(p),
                    deleteIcon: const Icon(Icons.close_rounded, size: 15),
                    onDeleted: () => _deletePreset(p),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _searchField() => Row(
    children: [
      Expanded(
        child: TextField(
          controller: _search,
          decoration: InputDecoration(
            labelText: 'Поиск: текст, номер, орган, владелец, теги, OCR',
            hintText: 'Операторы: status:overdue owner:Иванов tag:срочно due:<30d type:prescription noproof:',
            prefixIcon: const Icon(Icons.search_rounded, size: 19),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Очистить',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _cancelSearchDebounce();
                      _search.clear();
                      _update(_filter.copyWith(query: ''));
                    },
                  ),
          ),
          onChanged: _onSearchChanged,
        ),
      ),
    ],
  );

  Widget _buildViewsPanel(
    BuildContext context, {
    required List<SavedPreset> presets,
  }) {
    final theme = Theme.of(context);
    Widget item({
      required bool active,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      Widget? trailing,
    }) {
      return Material(
        color: active
            ? theme.colorScheme.primary.withValues(alpha: 0.1)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: active
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? theme.colorScheme.primary : null,
                    ),
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
          ),
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Text(
                'ПРЕДСТАВЛЕНИЯ',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
            ),
            for (final v in _builtInViews)
              item(
                active: _mode == 'docs' && _activeViewId == v.id,
                icon: v.icon,
                label: v.label,
                onTap: () {
                  setState(() => _mode = 'docs');
                  _applyBuiltIn(v);
                },
              ),
            if (presets.isNotEmpty) ...[
              const Divider(height: 18),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Text(
                  'СОХРАНЁННЫЕ',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              for (final p in presets)
                item(
                  active: _mode == 'docs' && _activeViewId == 'preset:${p.id}',
                  icon: Icons.bookmark_rounded,
                  label: p.name,
                  onTap: () => _applyPreset(p),
                  trailing: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _deletePreset(p),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
            const Divider(height: 18),
            item(
              active: _mode == 'items',
              icon: Icons.checklist_rounded,
              label: 'Пункты предписаний',
              onTap: () => setState(() => _mode = 'items'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBulkBar(BuildContext context) {
    final theme = Theme.of(context);
    final count = _selected.length;
    final allCount = _results.length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'Выбрано: $count',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(
              () => _selected.isEmpty
                  ? _selected.addAll(_results.map((v) => v.id))
                  : _selected.clear(),
            ),
            child: Text(
              _selected.length == allCount ? 'Снять выделение' : 'Выбрать все',
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: _bulkBundle,
            icon: const Icon(Icons.folder_zip_outlined, size: 17),
            label: const Text('Экспорт пакета'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkQrLabels,
            icon: const Icon(Icons.qr_code_2_rounded, size: 16),
            label: const Text('QR-ярлыки'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkAddTag,
            icon: const Icon(Icons.sell_outlined, size: 16),
            label: const Text('Добавить тег'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkRemoveTag,
            icon: const Icon(Icons.remove_circle_outline_rounded, size: 16),
            label: const Text('Удалить тег'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkCategory,
            icon: const Icon(Icons.label_outline_rounded, size: 16),
            label: const Text('Категория'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkWorkspace,
            icon: const Icon(Icons.drive_file_move_outline, size: 16),
            label: const Text('Пространство'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkOwner,
            icon: const Icon(Icons.person_outline_rounded, size: 16),
            label: const Text('Ответственный'),
          ),
          OutlinedButton.icon(
            key: const Key('registry-bulk-rename-btn'),
            onPressed: _bulkSmartRename,
            icon: const Icon(Icons.drive_file_rename_outline_rounded, size: 16),
            label: const Text('Умное переименование'),
          ),
          OutlinedButton.icon(
            key: const Key('registry-bulk-meta-btn'),
            onPressed: _bulkMetaEdit,
            icon: const Icon(Icons.edit_note_rounded, size: 16),
            label: const Text('Массовая правка'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkBuffers,
            icon: const Icon(Icons.tune_rounded, size: 16),
            label: const Text('Буферы'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkArchive,
            icon: const Icon(Icons.archive_outlined, size: 16),
            label: const Text('В архив'),
          ),
          OutlinedButton.icon(
            onPressed: _bulkTrash,
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('В корзину'),
          ),
          IconButton(
            tooltip: 'Снять выделение',
            onPressed: () => setState(_selected.clear),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Documents table
  // ---------------------------------------------------------------------------

  Widget _buildDocsList(BuildContext context, {required bool wide}) {
    final repo = AppScope.read(context).repo;
    if (!wide) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < _results.length; i++) ...[
              _DocListRow(
                view: _results[i],
                today: repo.today,
                selected: _selected.contains(_results[i].id),
                onSelect: () => _toggleSelect(_results[i].id),
                onPreview: () => _setPreview(_results[i].id),
                onTap: () => _openDoc(_results[i].id),
                onTagTap: (tag) => _update(_filter.copyWith(tagId: tag.name)),
              ),
              if (i < _results.length - 1) const Divider(height: 1),
            ],
          ],
        ),
      );
    }
    final cols = _allColumns.where((c) => _columns.contains(c.key)).toList();
    final tableWidth =
        44 + 44 + cols.fold<double>(0, (s, c) => s + c.width) + 16;
    final groups = _groupRows(_results);
    final theme = Theme.of(context);
    final allSelected =
        _results.isNotEmpty && _results.every((v) => _selected.contains(v.id));
    final someSelected = _selected.isNotEmpty && !allSelected;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: tableWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 38,
                color: theme.colorScheme.surfaceContainerHigh,
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Checkbox(
                        value: allSelected
                            ? true
                            : (someSelected ? null : false),
                        tristate: true,
                        onChanged: (_) => setState(() {
                          if (allSelected) {
                            _selected.removeAll(_results.map((v) => v.id));
                          } else {
                            _selected.addAll(_results.map((v) => v.id));
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 44),
                    for (final c in cols)
                      SizedBox(
                        width: c.width,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              c.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSurfaceVariant,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              for (final g in groups) ...[
                if (g.title != null)
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    color: (g.color ?? theme.colorScheme.primary).withValues(
                      alpha: 0.07,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 16,
                          decoration: BoxDecoration(
                            color: g.color ?? theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          g.title!,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: g.color ?? theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '· ${g.rows.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final v in g.rows) _buildTableRow(context, v, cols),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTableRow(
    BuildContext context,
    DocumentView v,
    List<_ColDef> cols,
  ) {
    final theme = Theme.of(context);
    final selected = _selected.contains(v.id);
    final previewing = _previewId == v.id;
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.06)
          : (previewing
                ? theme.colorScheme.secondaryContainer.withValues(alpha: 0.4)
                : Colors.transparent),
      child: InkWell(
        onTap: () => _openDoc(v.id),
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Checkbox(
                  value: selected,
                  onChanged: (_) => _toggleSelect(v.id),
                ),
              ),
              SizedBox(
                width: 44,
                child: IconButton(
                  tooltip: previewing
                      ? 'Закрыть предпросмотр'
                      : 'Предпросмотр и OCR',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _setPreview(previewing ? null : v.id),
                  icon: Icon(
                    previewing
                        ? Icons.visibility_rounded
                        : Icons.visibility_outlined,
                    size: 18,
                    color: previewing
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final c in cols)
                SizedBox(
                  width: c.width,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _cellContent(context, c.key, v),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cellContent(BuildContext context, String key, DocumentView v) {
    final theme = Theme.of(context);
    TextStyle? small({Color? color, FontWeight? weight}) =>
        theme.textTheme.bodySmall?.copyWith(
          color: color ?? theme.colorScheme.onSurface,
          fontWeight: weight,
          fontSize: 12.5,
        );
    Widget text(String s, {Color? color, FontWeight? weight}) => Text(
      s.isEmpty ? '—' : s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: small(
        color: s.isEmpty ? theme.colorScheme.onSurfaceVariant : color,
        weight: weight,
      ),
    );
    switch (key) {
      case 'status':
        return StatusPill(status: v.status, compact: true);
      case 'daysLeft':
        final due = v.effectiveDueDate;
        if (due == null || v.traffic.perpetual || !v.status.isActive)
          return text('—');
        final d = v.daysLeft;
        final label = d < 0
            ? 'просрочено'
            : (d == 0 ? 'сегодня' : '$d ${pluralRu(d, 'день', 'дня', 'дней')}');
        return text(label, color: v.status.color, weight: FontWeight.w700);
      case 'window':
        final s = v.traffic.submitByDate;
        if (s == null || !v.status.isActive) return text('—');
        return text(
          'до ${formatDate(s)}',
          color: v.traffic.submissionWindowTriggered
              ? DocRadarColors.trafficWarning
              : null,
          weight: v.traffic.submissionWindowTriggered ? FontWeight.w700 : null,
        );
      case 'type':
        return text(v.docTypeRu);
      case 'title':
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              v.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (v.tags.isNotEmpty)
              Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  for (final t in v.tags.take(3))
                    TagChip(name: t.name, colorHex: t.colorHex, compact: true),
                ],
              ),
          ],
        );
      case 'number':
        return text(v.doc.docNumber ?? '');
      case 'issueDate':
        return text(formatDate(v.issueDate));
      case 'dueDate':
        return text(formatDate(v.effectiveDueDate), weight: FontWeight.w600);
      case 'owner':
        return text((v.doc.ownerName ?? '').trim());
      case 'issuer':
        return text((v.doc.issuer ?? '').trim());
      case 'category':
        if ((v.doc.category ?? '').trim().isEmpty) return text('');
        return text(v.doc.category!.trim());
      case 'location':
        return text((v.doc.physicalLocation ?? '').trim());
      case 'cost':
        return v.effectiveCost == null
            ? text('')
            : text(
                formatMoneyFor(v.effectiveCost, v.effectiveCurrency),
                weight: FontWeight.w600,
              );
      case 'tags':
        if (v.tags.isEmpty) return text('');
        return Wrap(
          spacing: 4,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final t in v.tags.take(2))
              TagChip(name: t.name, colorHex: t.colorHex, compact: true),
            if (v.tags.length > 2)
              Text(
                '+${v.tags.length - 2}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        );
      case 'files':
        final n = v.attachments.where((a) => a.isDeleted == 0).length;
        if (n == 0) return text('—');
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.attach_file_rounded,
              size: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 2),
            Text('$n', style: small(weight: FontWeight.w700)),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  List<_RowGroup> _groupRows(List<DocumentView> rows) {
    if (_groupBy == 'none') return [_RowGroup(rows: rows)];
    final map = <String, List<DocumentView>>{};
    final colors = <String, Color>{};
    final order = <String>[];
    for (final v in rows) {
      String key;
      Color? color;
      switch (_groupBy) {
        case 'status':
          key = v.status.labelRu;
          color = v.status.color;
        case 'category':
          key = v.categoryLabel;
        case 'workspace':
          key = v.workspace.name;
        case 'owner':
          key = v.ownerLabel;
        default:
          key = '';
      }
      if (!map.containsKey(key)) {
        map[key] = [];
        if (color != null) colors[key] = color;
        order.add(key);
      }
      map[key]!.add(v);
    }
    if (_groupBy == 'status') {
      order.sort((a, b) {
        int idx(String label) =>
            TrafficStatus.values.indexWhere((s) => s.labelRu == label);
        final ia = idx(a), ib = idx(b);
        return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
      });
    } else {
      order.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return [
      for (final k in order)
        _RowGroup(title: k, color: colors[k], rows: map[k]!),
    ];
  }

  // ---------------------------------------------------------------------------
  // Action items mode
  // ---------------------------------------------------------------------------

  Widget _buildItemsList(
    BuildContext context, {
    required List<DocumentView> views,
  }) {
    final theme = Theme.of(context);
    final today = AppScope.of(context).repo.today;
    final q = _filter.query.trim().toLowerCase().replaceAll('ё', 'е');
    final rows = <({DocumentView view, ActionItem item})>[];
    for (final v in views) {
      for (final a in v.actionItems.where((a) => a.isDeleted == 0)) {
        final due = msToDate(a.dueDate);
        final done = a.status == 'done';
        final overdue =
            !done && due != null && calendarDaysBetween(today, due) < 0;
        switch (_itemFilter) {
          case 'open':
            if (done) continue;
          case 'overdue':
            if (!overdue) continue;
          case 'done':
            if (!done) continue;
        }
        if (q.isNotEmpty) {
          final hay =
              '${a.description} ${a.itemNumber ?? ''} ${a.assignee ?? ''} ${v.title} ${v.doc.docNumber ?? ''}'
                  .toLowerCase()
                  .replaceAll('ё', 'е');
          if (!hay.contains(q)) continue;
        }
        rows.add((view: v, item: a));
      }
    }
    rows.sort((a, b) {
      final doneA = a.item.status == 'done', doneB = b.item.status == 'done';
      if (doneA != doneB) return doneA ? 1 : -1;
      return a.item.dueDate.compareTo(b.item.dueDate);
    });
    if (rows.isEmpty) {
      return SectionCard(
        child: EmptyState(
          icon: Icons.checklist_rounded,
          title: 'Пунктов не найдено',
          message: 'Пункты предписаний появляются здесь, когда вы добавите их в карточку предписания (вкладка «Пункты»).',
          action: OutlinedButton.icon(
            onPressed: () => setState(() => _mode = 'docs'),
            icon: const Icon(Icons.description_outlined, size: 18),
            label: const Text('К списку документов'),
          ),
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            _ActionItemListRow(
              view: rows[i].view,
              item: rows[i].item,
              today: today,
              onTap: () => context.go('/doc/${rows[i].view.id}?tab=items'),
            ),
            if (i < rows.length - 1) const Divider(height: 1),
          ],
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              'Всего пунктов: ${rows.length} · всего предписаний с пунктами: ${rows.map((r) => r.view.id).toSet().length}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionItemListRow extends StatelessWidget {
  const _ActionItemListRow({
    required this.view,
    required this.item,
    required this.today,
    required this.onTap,
  });
  final DocumentView view;
  final ActionItem item;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = item.status == 'done';
    final due = msToDate(item.dueDate);
    final days = due == null ? null : calendarDaysBetween(today, due);
    final color = done
        ? DocRadarColors.trafficNeutral
        : (days == null
              ? DocRadarColors.trafficNeutral
              : (days < 0
                    ? DocRadarColors.trafficOverdue
                    : (days <= 3
                          ? DocRadarColors.trafficCritical
                          : (days <= 7
                                ? DocRadarColors.trafficWarning
                                : DocRadarColors.trafficOk))));
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                'п. ${item.itemNumber ?? '•'}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? theme.colorScheme.onSurfaceVariant : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      view.title,
                      if ((view.doc.docNumber ?? '').isNotEmpty)
                        '№ ${view.doc.docNumber}',
                      if ((item.assignee ?? '').trim().isNotEmpty)
                        'исп.: ${item.assignee!.trim()}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  due == null ? '—' : formatDate(due),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  done
                      ? 'исполнено'
                      : (days == null
                            ? ''
                            : (days < 0
                                  ? 'просрочен на ${-days} дн.'
                                  : (days == 0
                                        ? 'сегодня'
                                        : 'через $days дн.'))),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Split-view preview pane
// -----------------------------------------------------------------------------

class _PreviewPane extends StatelessWidget {
  const _PreviewPane({
    required this.view,
    required this.onClose,
    required this.onOpen,
  });
  final DocumentView view;
  final VoidCallback onClose;
  final VoidCallback onOpen;

  String _ocrText() {
    final b = StringBuffer();
    for (final a in view.attachments.where((a) => a.isDeleted == 0)) {
      final gz = a.ocrTextGz;
      if (gz == null || gz.isEmpty) continue;
      try {
        final text = utf8.decode(gzip.decode(gz), allowMalformed: true).trim();
        if (text.isEmpty) continue;
        if (b.isNotEmpty) b.write('\n\n— ${a.originalFilename} —\n');
        b.write(text);
      } catch (_) {}
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ocr = _ocrText();
    final t = view.traffic;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            color: theme.colorScheme.surfaceContainerHigh,
            child: Row(
              children: [
                const Icon(Icons.visibility_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Предпросмотр',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Закрыть предпросмотр',
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  view.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(status: view.status, compact: true),
                    if (view.isHandedOut)
                      _pill(theme, Icons.outbox_outlined, 'Оригинал выдан'),
                    if (view.proofAttachments.isNotEmpty)
                      _pill(
                        theme,
                        Icons.fact_check_outlined,
                        'Доказательств: ${view.proofAttachments.length}',
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _kv(theme, 'Тип', view.docTypeRu),
                _kv(theme, 'Владелец', view.ownerLabel),
                _kv(theme, 'Срок', formatDate(view.effectiveDueDate)),
                if (t.submitByDate != null && t.isActive)
                  _kv(theme, 'Подать не позднее', formatDate(t.submitByDate!)),
                _kv(
                  theme,
                  'Орган',
                  (view.doc.issuer ?? '').trim().isEmpty
                      ? '—'
                      : view.doc.issuer!.trim(),
                ),
                _kv(theme, 'Место оригинала', view.locationLabel),
                if (view.tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final t in view.tags)
                        TagChip(
                          name: t.name,
                          colorHex: t.colorHex,
                          compact: true,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  'Файлы и OCR · ${view.attachments.length}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                if (view.attachments.isEmpty)
                  Text(
                    'Вложений нет.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else ...[
                  for (final a
                      in view.attachments
                          .where((a) => a.isDeleted == 0)
                          .take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.attach_file_rounded, size: 14),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              a.originalFilename,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _ocrStatusLabel(a.ocrStatus),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 240),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: ocr.isEmpty
                      ? Text(
                          'Текст OCR не распознан или ещё обрабатывается.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      : SingleChildScrollView(
                          child: SelectableText(
                            ocr.length > 4000
                                ? '${ocr.substring(0, 4000)}…'
                                : ocr,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1.45,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onOpen,
                    icon: const Icon(Icons.open_in_new_rounded, size: 17),
                    label: const Text('Открыть карточку'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _ocrStatusLabel(String status) => switch (status) {
    'done' => 'OCR готов',
    'low_quality' => 'OCR: низкое качество',
    'empty' => 'OCR: текст не найден',
    'unavailable' => 'OCR недоступен',
    'pending' => 'OCR ожидает',
    'running' => 'OCR идёт',
    'failed' => 'OCR ошибка',
    'cancelled' => 'OCR отменён',
    'skipped' => 'без текста',
    _ => status,
  };

  static Widget _pill(ThemeData theme, IconData icon, String label) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  static Widget _kv(ThemeData theme, String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            k,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            v,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

// -----------------------------------------------------------------------------
// Shared bits
// -----------------------------------------------------------------------------

class _FilterDropdown<T> extends StatelessWidget {
  const _FilterDropdown({
    required this.width,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.alwaysNonNull = false,
  });
  final double width;
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final bool alwaysNonNull;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T?>(
            value: value,
            isExpanded: true,
            isDense: true,
            hint: Text(
              'Любой',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            items: [
              ...items,
              if (!alwaysNonNull)
                DropdownMenuItem<T?>(
                  value: null,
                  child: Text(
                    'Любой',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

class _DocListRow extends StatelessWidget {
  const _DocListRow({
    required this.view,
    required this.today,
    required this.onTap,
    this.selected,
    this.onSelect,
    this.onPreview,
    this.onTagTap,
  });
  final DocumentView view;
  final DateTime today;
  final VoidCallback onTap;
  final bool? selected;
  final VoidCallback? onSelect;
  final VoidCallback? onPreview;
  final ValueChanged<Tag>? onTagTap;

  static String _metaLine(DocumentView v) => [
    v.docTypeRu,
    if ((v.doc.docNumber ?? '').isNotEmpty) '№ ${v.doc.docNumber}',
    if ((v.doc.ownerName ?? '').trim().isNotEmpty) v.doc.ownerName!.trim(),
    if ((v.doc.category ?? '').trim().isNotEmpty) v.categoryLabel,
  ].join(' · ');

  List<Widget> _pills(ThemeData theme) {
    final v = view;
    return [
      if (v.attachments.isNotEmpty)
        _metaPill(theme, Icons.attach_file_rounded, '${v.attachments.length}'),
      if (v.doc.docType == 'prescription' && v.actionItems.isNotEmpty)
        _metaPill(
          theme,
          Icons.checklist_rounded,
          '${v.doneActionItems}/${v.actionItems.where((a) => a.isDeleted == 0).length}',
        ),
      if (v.isHandedOut) _metaPill(theme, Icons.outbox_outlined, 'выдан'),
      for (final t in v.tags.take(3))
        TagChip(
          name: t.name,
          colorHex: t.colorHex,
          compact: true,
          onTap: onTagTap == null ? null : () => onTagTap!(t),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 600
          ? _buildNarrow(context)
          : _buildWide(context),
    );
  }

  Widget _buildNarrow(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    final meta = _metaLine(v);
    final pills = _pills(theme);
    return Material(
      color: selected == true
          ? theme.colorScheme.primary.withValues(alpha: 0.06)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (onSelect != null)
                    Checkbox(
                      value: selected == true,
                      onChanged: (_) => onSelect!.call(),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  SoftIcon(
                    icon: docTypeIconData(v.doc.docType),
                    color: v.status.color,
                    size: 38,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  StatusPill(status: v.status, compact: true),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      deadlineSummary(v),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.25,
                      ),
                    ),
                  ),
                  if (onPreview != null)
                    IconButton(
                      tooltip: 'Предпросмотр и OCR',
                      visualDensity: VisualDensity.compact,
                      onPressed: onPreview,
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                    ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.6,
                    ),
                    size: 20,
                  ),
                ],
              ),
              if (pills.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: pills,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWide(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    final meta = _metaLine(v);
    return Material(
      color: selected == true
          ? theme.colorScheme.primary.withValues(alpha: 0.06)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          child: Row(
            children: [
              if (onSelect != null)
                Checkbox(
                  value: selected == true,
                  onChanged: (_) => onSelect!.call(),
                ),
              SoftIcon(
                icon: docTypeIconData(v.doc.docType),
                color: v.status.color,
                size: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (v.tags.isNotEmpty ||
                        v.attachments.isNotEmpty ||
                        v.actionItems.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: _pills(theme),
                      ),
                    ],
                  ],
                ),
              ),
              if (onPreview != null)
                IconButton(
                  tooltip: 'Предпросмотр и OCR',
                  visualDensity: VisualDensity.compact,
                  onPressed: onPreview,
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                ),
              const SizedBox(width: 4),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StatusPill(status: v.status, compact: true),
                  const SizedBox(height: 5),
                  SizedBox(
                    width: 130,
                    child: Text(
                      deadlineSummary(v),
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.6,
                ),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaPill(ThemeData theme, IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _DocTile extends StatelessWidget {
  const _DocTile({
    required this.view,
    required this.onTap,
    this.selected = false,
    this.onSelect,
    this.onPreview,
    this.onTagTap,
  });
  final DocumentView view;
  final VoidCallback onTap;
  final bool selected;
  final VoidCallback? onSelect;
  final VoidCallback? onPreview;
  final ValueChanged<Tag>? onTagTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: theme.colorScheme.primary, width: 1.5),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (onSelect != null)
                    Checkbox(
                      value: selected,
                      onChanged: (_) => onSelect!.call(),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  SoftIcon(
                    icon: docTypeIconData(v.doc.docType),
                    color: v.status.color,
                    size: 40,
                  ),
                  const Spacer(),
                  if (onPreview != null)
                    IconButton(
                      tooltip: 'Предпросмотр и OCR',
                      visualDensity: VisualDensity.compact,
                      onPressed: onPreview,
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                    ),
                  StatusPill(status: v.status, compact: true),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                v.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${v.docTypeRu} · ${v.categoryLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (v.tags.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final t in v.tags.take(3))
                      TagChip(
                        name: t.name,
                        colorHex: t.colorHex,
                        compact: true,
                        onTap: onTagTap == null ? null : () => onTagTap!(t),
                      ),
                    if (v.tags.length > 3)
                      Text(
                        '+${v.tags.length - 3}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      deadlineSummary(v),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (v.attachments.isNotEmpty)
                    _chip(
                      theme,
                      Icons.attach_file_rounded,
                      '${v.attachments.length} ф.',
                    ),
                  if (v.totalPages > 0)
                    _chip(
                      theme,
                      Icons.description_outlined,
                      '${v.totalPages} с.',
                    ),
                  if (v.effectiveCost != null)
                    _chip(
                      theme,
                      Icons.payments_outlined,
                      formatMoneyFor(v.effectiveCost, v.effectiveCurrency),
                    ),
                  const Spacer(),
                  if (v.daysLeft != 0 &&
                      v.status.isActive &&
                      !v.traffic.perpetual)
                    Text(
                      v.daysLeft > 0
                          ? '${v.daysLeft} ${pluralRu(v.daysLeft, 'день', 'дня', 'дней')}'
                          : 'просрочен',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: v.status.color,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(ThemeData theme, IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}
