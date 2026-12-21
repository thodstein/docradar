import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/database/app_database.dart';
import '../../core/pdf/bundle_models.dart';
import '../../core/utils/dr_date.dart';
import '../../data/document_repository.dart';
import '../../data/models.dart';
import '../widgets/common.dart';
import '../widgets/document_card_editor.dart';
import '../widgets/document_files.dart';
import '../widgets/new_document_dialog.dart';

const linkTypeLabels = <String, String>{
  'related': 'Связанный документ',
  'basis': 'Основание',
  'response': 'Ответ / реакция',
  'addendum': 'Дополнение',
  'version': 'Предыдущая версия',
  'substitute': 'Замена',
};

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({super.key, required this.docId, this.initialAttachmentId, this.initialTab});

  final String docId;
  final String? initialAttachmentId;
  final String? initialTab;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  int _tab = 0;
  Map<String, Map<int, List<NormalizedRect>>> _redactions = {};
  List<AuditEntry> _audit = const [];
  String? _loadedRedactionsFor;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tab = switch (widget.initialTab) {
      'files' => 1,
      'items' => 2,
      'links' || 'history' => 3,
      _ => 0,
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = AppScope.of(context).viewById(widget.docId);
    if (view != null && _loadedRedactionsFor != view.id) {
      _loadedRedactionsFor = view.id;
      _redactions = _parseRedactions(view.doc.customFieldsJson);
      _reloadAudit();
    }
  }

  static Map<String, Map<int, List<NormalizedRect>>> _parseRedactions(String customFieldsJson) {
    final out = <String, Map<int, List<NormalizedRect>>>{};
    try {
      final root = jsonDecode(customFieldsJson);
      if (root is! Map) return out;
      final raw = root['redactions'];
      if (raw is! Map) return out;
      raw.forEach((attKey, pages) {
        if (pages is! Map) return;
        final map = <int, List<NormalizedRect>>{};
        pages.forEach((pageKey, list) {
          final page = int.tryParse(pageKey.toString());
          if (page == null || list is! List) return;
          final rects = <NormalizedRect>[];
          for (final item in list) {
            if (item is Map) {
              try {
                rects.add(NormalizedRect.fromJson(item.cast<String, dynamic>()).clamp());
              } catch (_) {}
            }
          }
          if (rects.isNotEmpty) map[page] = rects;
        });
        if (map.isNotEmpty) out[attKey.toString()] = map;
      });
    } catch (_) {}
    return out;
  }

  Future<void> _reloadAudit() async {
    try {
      final list = await AppScope.read(context).repo.auditFor(widget.docId);
      if (mounted) setState(() => _audit = list);
    } catch (_) {}
  }

  Future<void> _persistRedactions() async {
    final controller = AppScope.read(context);
    try {
      final latest = await controller.repo.loadView(widget.docId);
      if (latest == null) return;
      Map<String, dynamic> cf = {};
      try {
        final decoded = jsonDecode(latest.doc.customFieldsJson);
        if (decoded is Map) cf = decoded.cast<String, dynamic>();
      } catch (_) {}
      final encoded = <String, dynamic>{};
      _redactions.forEach((attId, pages) {
        if (pages.isEmpty) return;
        final pageMap = <String, dynamic>{};
        pages.forEach((page, rects) {
          if (rects.isNotEmpty) pageMap['$page'] = rects.map((r) => r.toJson()).toList();
        });
        if (pageMap.isNotEmpty) encoded[attId] = pageMap;
      });
      if (encoded.isEmpty) {
        cf.remove('redactions');
      } else {
        cf['redactions'] = encoded;
      }
      await controller.repo.patchDocument(
        widget.docId,
        DocumentsCompanion(customFieldsJson: d.Value(jsonEncode(cf))),
        auditEvent: 'redactions_changed',
        auditPayload: {'attachments': encoded.length},
      );
      await controller.refresh();
      unawaitedAudit();
    } catch (_) {}
  }

  void unawaitedAudit() {
    // ignore: discarded_futures
    _reloadAudit();
  }

  void _onRedactionsChanged(String attId, Map<int, List<NormalizedRect>> zones) {
    final next = {..._redactions};
    if (zones.isEmpty) {
      next.remove(attId);
    } else {
      next[attId] = zones;
    }
    setState(() => _redactions = next);
    // ignore: discarded_futures
    _persistRedactions();
  }

  Future<void> _run(Future<void> Function() action, {String? okMessage}) async {
    if (_busy) return;
    final controller = AppScope.read(context);
    setState(() => _busy = true);
    try {
      await action();
      await controller.refresh();
      if (mounted && okMessage != null) showSnack(context, okMessage);
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось выполнить действие: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _snooze(DocumentView view) async {
    final picked = await pickDateRu(
      context,
      initial: view.effectiveDueDate ?? dateOnly(DateTime.now()).add(const Duration(days: 7)),
      helpText: 'Новый срок исполнения',
    );
    if (picked == null || !mounted) return;
    final controller = AppScope.read(context);
    await _run(() => controller.repo.snoozeDueDate(view.id, picked), okMessage: 'Срок перенесён на ${formatDate(picked)}.');
  }

  Future<void> _delete(DocumentView view) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить документ?',
      message: '«${view.title}» будет перемещён в корзину. Его можно восстановить в течение 30 дней — вложения и история сохранятся.',
      confirmLabel: 'В корзину',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.softDeleteDocument(view.id);
    await controller.refresh();
    if (mounted) {
      showSnack(context, 'Документ перемещён в корзину.');
      context.go('/registry');
    }
  }

  Future<void> _duplicate(DocumentView view) async {
    if (_busy) return;
    final controller = AppScope.read(context);
    setState(() => _busy = true);
    String? createdId;
    try {
      final created = await controller.repo.duplicateDocument(view.id);
      createdId = created.id;
      await controller.refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось создать копию: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (createdId != null && mounted) {
      showSnack(context, 'Создана копия документа.');
      context.go('/doc/$createdId');
    }
  }

  Future<void> _newVersion(DocumentView view) async {
    final result = await showDialog<({DateTime issue, DateTime due})>(
      context: context,
      builder: (_) => _NewVersionDialog(view: view),
    );
    if (result == null || !mounted) return;
    final controller = AppScope.read(context);
    final DocumentView created;
    try {
      created = await controller.repo.createNewVersion(view.id, newIssueDate: result.issue, newDueDate: result.due);
      await controller.refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось создать версию: $e', error: true);
      return;
    }
    if (mounted) {
      showSnack(context, 'Новая версия создана. Предыдущая версия перемещена в архив.');
      context.go('/doc/${created.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final view = controller.viewById(widget.docId);

    if (view == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyState(
            icon: Icons.search_off_rounded,
            title: 'Документ не найден',
            message: 'Возможно, он был удалён или ещё не синхронизирован с этого устройства.',
            action: FilledButton.icon(onPressed: () => context.go('/registry'), icon: const Icon(Icons.inventory_2_outlined, size: 18), label: const Text('В реестр')),
          ),
        ),
      );
    }

    final showItems = view.doc.docType == 'prescription' || view.actionItems.isNotEmpty;
    final activeItems = view.actionItems.where((a) => a.isDeleted == 0).toList();
    final tabs = [
      'Карточка',
      'Файлы (${view.attachments.length})',
      if (showItems) 'Пункты (${view.doneActionItems}/${activeItems.length})',
      'Связи и история',
    ];
    final tabIndex = _tab.clamp(0, tabs.length - 1);
    final tabKind = tabIndex == 0 ? 0 : (tabIndex == 1 ? 1 : (showItems && tabIndex == 2 ? 2 : 3));
    final Widget body = switch (tabKind) {
      0 => DocumentCardEditor(view: view, onSaved: () => setState(() => _tab = 0)),
      1 => DocumentFilesTab(
          view: view,
          initialAttachmentId: widget.initialAttachmentId,
          redactions: _redactions,
          onRedactionsChanged: _onRedactionsChanged,
        ),
      2 => _ActionItemsTab(view: view),
      _ => _LinksAndHistoryTab(
          view: view,
          audit: _audit,
          onDuplicate: () => _duplicate(view),
          onNewVersion: () => _newVersion(view),
          onChanged: () {
            setState(() {});
            unawaitedAudit();
          },
        ),
    };

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 860;
      final pad = wide ? 28.0 : 16.0;
      final totalsZones = _redactions.values.fold<int>(0, (s, m) => s + m.values.fold<int>(0, (a, l) => a + l.length));
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, wide ? 22 : 12, pad, 36),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1220),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => context.canPop() ? context.pop() : context.go('/registry'),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Flexible(child: Text(view.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.15))),
                                StatusPill(status: view.status),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                view.docTypeRu,
                                if ((view.doc.docNumber ?? '').isNotEmpty) '№ ${view.doc.docNumber}',
                                view.categoryLabel,
                                view.workspace.name,
                                if (view.isInbox) 'входящий',
                              ].join(' · '),
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (view.isInbox)
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(() => controller.repo.markInboxProcessed(view.id), okMessage: 'Документ перенесён в реестр.'),
                          icon: const Icon(Icons.done_all_rounded, size: 18),
                          label: const Text('Перенести в реестр'),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: view.attachments.isEmpty ? null : () => showDialog<void>(context: context, barrierDismissible: false, builder: (_) => BundleExportDialog(view: view, redactions: _redactions)),
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                        label: Text(totalsZones > 0 ? 'PDF-пакет · вычёркиваний: $totalsZones' : 'PDF-пакет'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showDialog<void>(context: context, builder: (_) => QrLabelDialog(view: view)),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: const Text('QR-этикетка'),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Ещё',
                        enabled: !_busy,
                        onSelected: (action) async {
                          switch (action) {
                            case 'clone':
                              await _duplicate(view);
                            case 'version':
                              await _newVersion(view);
                            case 'snooze':
                              await _snooze(view);
                            case 'delete':
                              await _delete(view);
                          }
                        },
                        itemBuilder: (ctx) => const [
                          PopupMenuItem(value: 'clone', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.content_copy_rounded, size: 18), title: Text('Дублировать документ'))),
                          PopupMenuItem(value: 'version', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.history_rounded, size: 18), title: Text('Новая версия (периодический)'))),
                          PopupMenuItem(value: 'snooze', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.snooze_rounded, size: 18), title: Text('Перенести срок…'))),
                          PopupMenuDivider(),
                          PopupMenuItem(value: 'delete', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_outline_rounded, size: 18, color: DocRadarColors.trafficOverdue), title: Text('Удалить в корзину', style: TextStyle(color: DocRadarColors.trafficOverdue)))),
                        ],
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: theme.colorScheme.outlineVariant)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.more_horiz_rounded, size: 20),
                            const SizedBox(width: 4),
                            Text('Ещё', style: theme.textTheme.labelLarge),
                          ]),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _TrafficStrip(view: view, onOpenFiles: view.attachments.isNotEmpty ? () => setState(() => _tab = 1) : null),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (view.status != TrafficStatus.done && view.status != TrafficStatus.archived)
                        _QuickStatus(icon: Icons.hourglass_top_rounded, label: 'В работе', active: view.status == TrafficStatus.inProgress, color: DocRadarColors.trafficInProgress, onTap: _busy ? null : () => _run(() => controller.repo.markinWork(view.id), okMessage: 'Статус: в работе.')),
                      if (view.status != TrafficStatus.done)
                        _QuickStatus(icon: Icons.task_alt_rounded, label: 'Исполнено', active: false, color: DocRadarColors.trafficOk, onTap: _busy ? null : () => _run(() => controller.repo.markDone(view.id), okMessage: 'Отмечено как исполненное.')),
                      if (view.status != TrafficStatus.archived)
                        _QuickStatus(icon: Icons.archive_outlined, label: 'В архив', active: false, color: DocRadarColors.trafficNeutral, onTap: _busy ? null : () => _run(() => controller.repo.archiveDocument(view.id), okMessage: 'Документ перемещён в архив.')),
                      if (view.doc.statusOverride != null && view.doc.statusOverride != 'in_progress')
                        _QuickStatus(icon: Icons.restart_alt_rounded, label: 'Вернуть в работу', active: false, color: DocRadarColors.petrol, onTap: _busy ? null : () => _run(() => controller.repo.returnToWork(view.id), okMessage: 'Документ снова в работе.')),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        ChoiceChip(
                          label: Text(tabs[i]),
                          selected: i == tabIndex,
                          onSelected: (_) => setState(() => _tab = i),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  body,
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _TrafficStrip extends StatelessWidget {
  const _TrafficStrip({required this.view, this.onOpenFiles});
  final DocumentView view;
  final VoidCallback? onOpenFiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = view.traffic;
    final color = view.status.color;
    final due = view.effectiveDueDate;
    final unit = t.isWorkdaysMode ? 'раб. дн.' : 'дн.';
    String detail;
    if (t.perpetual) {
      detail = 'Бессрочный документ — срок не отслеживается';
    } else if (due == null) {
      detail = view.doc.docType == 'prescription' && view.actionItems.isNotEmpty
          ? 'Срок определяется ближайшим открытым пунктом предписания'
          : 'Срок не назначен — добавьте дату в карточке';
    } else if (view.status == TrafficStatus.done || view.status == TrafficStatus.archived) {
      detail = 'Срок был: ${formatDateLongRu(due)}';
    } else if (t.daysLeft < 0) {
      detail = 'Просрочено на ${-t.daysLeft} $unit · срок ${formatDateLongRu(due)}';
    } else {
      detail = 'Осталось ${t.daysLeft} $unit · срок ${formatDateLongRu(due)}';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          SoftIcon(icon: Icons.traffic_rounded, color: color, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Светофор: ${view.status.labelRu}', style: theme.textTheme.titleSmall?.copyWith(color: color, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(detail, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                if (t.submissionWindowTriggered && t.submitByDate != null && t.isActive)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text('Окно подачи: до ${formatDateLongRu(t.submitByDate!)} (за вычетом запаса времени)', style: theme.textTheme.labelSmall?.copyWith(color: DocRadarColors.trafficWarning, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ),
          if (onOpenFiles != null)
            TextButton(onPressed: onOpenFiles, child: Text('Файлы (${view.attachments.length})')),
        ],
      ),
    );
  }
}

class _QuickStatus extends StatelessWidget {
  const _QuickStatus({required this.icon, required this.label, required this.active, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final bool active;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: active ? color : theme.colorScheme.onSurface,
        backgroundColor: active ? color.withValues(alpha: 0.1) : null,
        side: BorderSide(color: active ? color : theme.colorScheme.outlineVariant),
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(active ? Icons.radio_button_checked_rounded : icon, size: 17),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }
}

// -----------------------------------------------------------------------------
// Action items (prescription clauses)
// -----------------------------------------------------------------------------

class _ActionItemsTab extends StatelessWidget {
  const _ActionItemsTab({required this.view});
  final DocumentView view;

  Future<void> _editItem(BuildContext context, {ActionItem? item}) async {
    final controller = AppScope.read(context);
    final result = await showDialog<_ActionItemInput>(
      context: context,
      builder: (_) => _ActionItemDialog(item: item, nextNumber: '${view.actionItems.where((a) => a.isDeleted == 0).length + 1}', defaultDue: view.effectiveDueDate ?? dateOnly(DateTime.now()).add(const Duration(days: 30))),
    );
    if (result == null || !context.mounted) return;
    try {
      if (item == null) {
        await controller.repo.addActionItem(view.id, itemNumber: result.itemNumber, description: result.description, assignee: result.assignee, dueDate: result.dueDate, notes: result.notes);
      } else {
        await controller.repo.updateActionItem(item.id, itemNumber: result.itemNumber, description: result.description, assignee: result.assignee, dueDate: result.dueDate, notes: result.notes);
      }
      await controller.refresh();
      if (context.mounted) showSnack(context, item == null ? 'Пункт добавлен.' : 'Пункт сохранён.');
    } catch (e) {
      if (context.mounted) showSnack(context, 'Не удалось сохранить пункт: $e', error: true);
    }
  }

  Future<void> _toggle(BuildContext context, ActionItem item) async {
    final controller = AppScope.read(context);
    await controller.repo.setActionItemStatus(item.id, item.status == 'done' ? 'pending' : 'done');
    await controller.refresh();
  }

  Future<void> _delete(BuildContext context, ActionItem item) async {
    final ok = await confirmAction(context, title: 'Удалить пункт?', message: 'Пункт «${item.description}» будет удалён из предписания.', confirmLabel: 'Удалить', destructive: true);
    if (!ok || !context.mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.deleteActionItem(item.id);
    await controller.refresh();
  }

  Future<void> _submitAll(BuildContext context) async {
    final controller = AppScope.read(context);
    final open = view.actionItems.where((a) => a.isDeleted == 0 && a.status != 'done').toList();
    if (open.isEmpty) return;
    final ok = await confirmAction(context, title: 'Отметить всё исполненным?', message: 'Открытых пунктов: ${open.length}. Все они будут отмечены как выполненные, а документ — как исполненный.', confirmLabel: 'Отметить всё');
    if (!ok || !context.mounted) return;
    for (final item in open) {
      await controller.repo.setActionItemStatus(item.id, 'done');
    }
    await controller.repo.markDone(view.id);
    await controller.refresh();
    if (context.mounted) showSnack(context, 'Все пункты отмечены исполненными.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = view.actionItems.where((a) => a.isDeleted == 0).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.dueDate.compareTo(b.dueDate);
      });
    final open = items.where((a) => a.status != 'done').length;
    final today = AppScope.of(context).repo.today;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'Пункты предписания · ${items.length}',
          subtitle: items.isEmpty ? 'Добавьте пункты с отдельными сроками — ближайший открытый срок станет сроком предписания' : 'Исполнено ${items.length - open} из ${items.length}${open > 0 ? ' · открытых: $open' : ' · все пункты выполнены'}',
          icon: Icons.checklist_rounded,
          trailing: Wrap(spacing: 8, children: [
            if (open > 0) OutlinedButton.icon(onPressed: () => _submitAll(context), icon: const Icon(Icons.done_all_rounded, size: 17), label: const Text('Исполнить всё')),
            FilledButton.tonalIcon(onPressed: () => _editItem(context), icon: const Icon(Icons.add_rounded, size: 17), label: const Text('Добавить пункт')),
          ]),
          child: items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: EmptyState(icon: Icons.playlist_add_rounded, title: 'Пунктов пока нет', message: 'Внесите требования предписания: у каждого пункта может быть свой срок, ответственный и примечание.'),
                )
              : Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      _ActionItemRow(
                        item: items[i],
                        today: today,
                        onToggle: () => _toggle(context, items[i]),
                        onEdit: () => _editItem(context, item: items[i]),
                        onDelete: () => _delete(context, items[i]),
                      ),
                      if (i < items.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.info_outline_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Пункты с истёкшим сроком не делают предписание «просроченным», если выбран другой ближайший срок; однако они подсвечиваются красным. Пункты входят в PDF-пакет в режиме предписания.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
          ),
        ]),
      ],
    );
  }
}

class _ActionItemRow extends StatelessWidget {
  const _ActionItemRow({required this.item, required this.today, required this.onToggle, required this.onEdit, required this.onDelete});
  final ActionItem item;
  final DateTime today;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = item.status == 'done';
    final due = msToDate(item.dueDate);
    final days = due == null ? null : dateOnly(due).difference(dateOnly(today)).inDays;
    final color = done ? DocRadarColors.trafficNeutral : (days == null ? DocRadarColors.trafficNeutral : (days < 0 ? DocRadarColors.trafficOverdue : (days <= 3 ? DocRadarColors.trafficCritical : (days <= 7 ? DocRadarColors.trafficWarning : DocRadarColors.trafficOk))));
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(value: done, onChanged: (_) => onToggle()),
            const SizedBox(width: 4),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
              child: Text(item.itemNumber ?? '•', style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.description, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.3, decoration: done ? TextDecoration.lineThrough : null, color: done ? theme.colorScheme.onSurfaceVariant : null)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (due != null)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.event_rounded, size: 13, color: color),
                        const SizedBox(width: 4),
                        Text(
                          done ? 'срок был ${formatDate(due)}' : 'до ${formatDate(due)}${days != null ? (days < 0 ? ' · просрочен на ${-days} ${pluralRu(-days, 'день', 'дня', 'дней')}' : ' · ${daysLeftRu(days)}') : ''}',
                          style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
                        ),
                      ]),
                    if ((item.assignee ?? '').trim().isNotEmpty)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.person_outline_rounded, size: 13, color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 3),
                        Text(item.assignee!.trim(), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ]),
                    if ((item.notes ?? '').trim().isNotEmpty)
                      Text(item.notes!.trim(), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontStyle: FontStyle.italic)),
                  ]),
                ],
              ),
            ),
            IconButton(tooltip: done ? 'Вернуть в работу' : 'Отметить исполненным', visualDensity: VisualDensity.compact, onPressed: onToggle, icon: Icon(done ? Icons.undo_rounded : Icons.check_circle_outline_rounded, size: 20, color: done ? theme.colorScheme.onSurfaceVariant : DocRadarColors.trafficOk)),
            IconButton(tooltip: 'Изменить пункт', visualDensity: VisualDensity.compact, onPressed: onEdit, icon: const Icon(Icons.edit_outlined, size: 18)),
            IconButton(tooltip: 'Удалить пункт', visualDensity: VisualDensity.compact, onPressed: onDelete, icon: Icon(Icons.delete_outline_rounded, size: 19, color: theme.colorScheme.error)),
          ],
        ),
      ),
    );
  }
}

class _ActionItemInput {
  const _ActionItemInput({required this.itemNumber, required this.description, required this.assignee, required this.dueDate, required this.notes});
  final String itemNumber;
  final String description;
  final String assignee;
  final DateTime dueDate;
  final String notes;
}

class _ActionItemDialog extends StatefulWidget {
  const _ActionItemDialog({this.item, required this.nextNumber, required this.defaultDue});
  final ActionItem? item;
  final String nextNumber;
  final DateTime defaultDue;

  @override
  State<_ActionItemDialog> createState() => _ActionItemDialogState();
}

class _ActionItemDialogState extends State<_ActionItemDialog> {
  late final TextEditingController _number;
  late final TextEditingController _description;
  late final TextEditingController _assignee;
  late final TextEditingController _notes;
  late DateTime _due;
  String? _error;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _number = TextEditingController(text: it?.itemNumber ?? widget.nextNumber);
    _description = TextEditingController(text: it?.description ?? '');
    _assignee = TextEditingController(text: it?.assignee ?? '');
    _notes = TextEditingController(text: it?.notes ?? '');
    _due = msToDate(it?.dueDate) ?? widget.defaultDue;
  }

  @override
  void dispose() {
    _number.dispose();
    _description.dispose();
    _assignee.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.item != null;
    return AlertDialog(
      title: Text(editing ? 'Пункт предписания' : 'Новый пункт предписания'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                SizedBox(width: 110, child: TextField(controller: _number, decoration: const InputDecoration(labelText: '№ п/п'))),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final picked = await pickDateRu(context, initial: _due, helpText: 'Срок исполнения пункта');
                      if (picked != null && mounted) setState(() => _due = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Срок исполнения *', prefixIcon: Icon(Icons.event_rounded, size: 18)),
                      child: Text(formatDate(_due)),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                autofocus: true,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(labelText: 'Требование / описание *', alignLabelWithHint: true),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              TextField(controller: _assignee, decoration: const InputDecoration(labelText: 'Ответственный', prefixIcon: Icon(Icons.person_outline_rounded, size: 18))),
              const SizedBox(height: 12),
              TextField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Примечание (что приложить, куда подать)')),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 13))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton.icon(
          onPressed: () {
            if (_description.text.trim().isEmpty) {
              setState(() => _error = 'Опишите требование пункта.');
              return;
            }
            Navigator.of(context).pop(_ActionItemInput(
              itemNumber: _number.text.trim(),
              description: _description.text.trim(),
              assignee: _assignee.text.trim(),
              dueDate: _due,
              notes: _notes.text.trim(),
            ));
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(editing ? 'Сохранить' : 'Добавить'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Links, versions, audit
// -----------------------------------------------------------------------------

class _LinksAndHistoryTab extends StatelessWidget {
  const _LinksAndHistoryTab({required this.view, required this.audit, required this.onDuplicate, required this.onNewVersion, required this.onChanged});
  final DocumentView view;
  final List<AuditEntry> audit;
  final VoidCallback onDuplicate;
  final VoidCallback onNewVersion;
  final VoidCallback onChanged;

  Future<void> _addLink(BuildContext context) async {
    final result = await showDialog<({String targetId, String linkType})>(
      context: context,
      builder: (_) => _AddLinkDialog(current: view),
    );
    if (result == null || !context.mounted) return;
    final controller = AppScope.read(context);
    try {
      await controller.repo.addLink(sourceDocId: view.id, targetDocId: result.targetId, linkType: result.linkType);
      await controller.refresh();
      onChanged();
      if (context.mounted) showSnack(context, 'Связь добавлена.');
    } catch (e) {
      if (context.mounted) showSnack(context, 'Не удалось добавить связь: $e', error: true);
    }
  }

  Future<void> _removeLink(BuildContext context, DocumentLink link) async {
    final controller = AppScope.read(context);
    await controller.repo.removeLink(link.id);
    await controller.refresh();
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final links = view.links;

    return AdaptiveTwoPane(
      breakpoint: 1040,
      leftFlex: 5,
      rightFlex: 6,
      left: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: 'Связи между документами · ${links.length}',
            subtitle: 'Основания, ответы, дополнения и предыдущие версии',
            icon: Icons.hub_outlined,
            trailing: FilledButton.tonalIcon(onPressed: () => _addLink(context), icon: const Icon(Icons.add_link_rounded, size: 17), label: const Text('Добавить')),
            child: links.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: EmptyState(icon: Icons.hub_outlined, title: 'Связей пока нет', message: 'Свяжите предписание с ответом или письмо с основанием — переходы будут доступны из обеих карточек.'),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < links.length; i++) ...[
                        _LinkRow(view: view, link: links[i], onTap: (targetId) => context.go('/doc/$targetId'), onRemove: () => _removeLink(context, links[i])),
                        if (i < links.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Версии и дубликаты',
            subtitle: 'Для периодических документов: новая версия архивирует предыдущую',
            icon: Icons.history_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (view.doc.parentVersionId != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => context.go('/doc/${view.doc.parentVersionId}'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          const Icon(Icons.history_rounded, size: 17),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Предыдущая версия: ${controller.viewById(view.doc.parentVersionId!)?.title ?? view.doc.parentVersionId!}', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
                          const Icon(Icons.chevron_right_rounded, size: 18),
                        ]),
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(onPressed: onDuplicate, icon: const Icon(Icons.content_copy_rounded, size: 17), label: const Text('Дублировать')),
                    OutlinedButton.icon(onPressed: onNewVersion, icon: const Icon(Icons.library_add_check_outlined, size: 17), label: const Text('Новая версия')),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Новая версия получает те же реквизиты с новыми датами выдачи и срока; старая версия остаётся в архиве и связывается с новой. Вложения в новую версию добавляются отдельно.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Хранение оригинала',
            icon: Icons.inventory_2_outlined,
            child: Column(
              children: [
                InfoRow(label: 'Статус', value: custodyStatusTitle(view.doc.custodyStatus), icon: Icons.flag_outlined),
                InfoRow(label: 'У кого находится', value: (view.doc.custodyHolder ?? '').trim().isEmpty ? '—' : view.doc.custodyHolder!.trim(), icon: Icons.person_search_outlined),
                InfoRow(label: 'Место хранения', value: view.locationLabel, icon: Icons.place_outlined),
                if (msToDate(view.doc.custodyGivenAt) != null) InfoRow(label: 'Передан', value: formatDate(msToDate(view.doc.custodyGivenAt)!), icon: Icons.logout_rounded),
                if (msToDate(view.doc.custodyReturnDue) != null) InfoRow(label: 'Ожидаемый возврат', value: formatDate(msToDate(view.doc.custodyReturnDue)!), icon: Icons.event_repeat_rounded),
              ],
            ),
          ),
        ],
      ),
      right: SectionCard(
        title: 'История и журнал аудита · ${audit.length}',
        subtitle: 'Каждое изменение хранится локально с отметкой времени и устройства',
        icon: Icons.timeline_rounded,
        child: audit.isEmpty
            ? const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: EmptyState(icon: Icons.timeline_rounded, title: 'Событий пока нет', message: 'Здесь появятся создания, изменения статусов, загрузки файлов и экспорт.'))
            : Column(
                children: [
                  for (final e in audit)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Builder(builder: (context) {
                        final t = DateTime.fromMillisecondsSinceEpoch(e.createdAt);
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SoftIcon(icon: _auditIcon(e.eventType), size: 32, color: _auditColor(e.eventType)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(VaultRepository.auditLabel(e.eventType), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                                  if (_auditDetail(e.payloadJson).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(_auditDetail(e.payloadJson), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3))),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(formatDate(t), style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                                Text('${twoDigits(t.hour)}:${twoDigits(t.minute)}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                              ],
                            ),
                          ],
                        );
                      }),
                    ),
                ],
              ),
      ),
    );
  }

  static IconData _auditIcon(String type) => switch (type) {
        'created' || 'received' => Icons.add_circle_outline_rounded,
        'updated' => Icons.edit_outlined,
        'deleted' => Icons.delete_outline_rounded,
        'restored' => Icons.restore_rounded,
        'status_changed' => Icons.flag_outlined,
        'due_date_changed' => Icons.event_rounded,
        'attachment_added' => Icons.attach_file_rounded,
        'attachment_removed' => Icons.remove_circle_outline_rounded,
        'ocr_done' => Icons.document_scanner_outlined,
        'item_added' || 'item_done' || 'item_reopened' => Icons.checklist_rounded,
        'linked' => Icons.hub_outlined,
        'exported' => Icons.picture_as_pdf_rounded,
        'redactions_changed' => Icons.visibility_off_rounded,
        _ => Icons.circle_outlined,
      };

  static Color _auditColor(String type) => switch (type) {
        'deleted' || 'item_reopened' => DocRadarColors.trafficOverdue,
        'exported' || 'created' || 'received' => DocRadarColors.petrol,
        'item_done' || 'status_changed' => DocRadarColors.trafficOk,
        _ => DocRadarColors.trafficNeutral,
      };

  static String _auditDetail(String payloadJson) {
    try {
      final map = jsonDecode(payloadJson);
      if (map is! Map || map.isEmpty) return '';
      final parts = <String>[];
      map.forEach((k, v) {
        final value = v?.toString() ?? '';
        if (value.isEmpty) return;
        final key = switch (k.toString()) {
          'filename' => 'файл',
          'due' => 'срок',
          'due_date' => 'новый срок',
          'status' => 'статус',
          'description' => 'пункт',
          'role' => 'роль',
          'format' => 'формат',
          'pages' => 'страниц',
          'size' => 'байт',
          'link_type' => 'тип связи',
          'attachments' => 'вложений с зонами',
          _ => k.toString(),
        };
        parts.add('$key: $value');
      });
      return parts.join(' · ');
    } catch (_) {
      return '';
    }
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.view, required this.link, required this.onTap, required this.onRemove});
  final DocumentView view;
  final DocumentLink link;
  final ValueChanged<String> onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final outgoing = link.sourceDocId == view.id;
    final otherId = outgoing ? link.targetDocId : link.sourceDocId;
    final other = controller.viewById(otherId);
    final typeLabel = linkTypeLabels[link.linkType] ?? link.linkType;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: other == null ? null : () => onTap(otherId),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            SoftIcon(icon: outgoing ? Icons.subdirectory_arrow_right_rounded : Icons.subdirectory_arrow_left_rounded, size: 34, color: other?.status.color ?? DocRadarColors.trafficNeutral),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(other?.title ?? 'Документ недоступен', maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('${outgoing ? 'От этого документа' : 'К этому документу'} · $typeLabel${other != null ? ' · ${other.status.labelRu}' : ''}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            IconButton(tooltip: 'Удалить связь', onPressed: onRemove, icon: Icon(Icons.link_off_rounded, size: 19, color: theme.colorScheme.error)),
          ],
        ),
      ),
    );
  }
}

class _AddLinkDialog extends StatefulWidget {
  const _AddLinkDialog({required this.current});
  final DocumentView current;

  @override
  State<_AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<_AddLinkDialog> {
  final _search = TextEditingController();
  String? _targetId;
  String _linkType = 'related';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final q = _search.text.trim().toLowerCase();
    final candidates = controller.views
        .where((v) => v.id != widget.current.id && !v.isInbox && v.doc.isDeleted == 0)
        .where((v) => q.isEmpty || '${v.title} ${v.doc.docNumber ?? ''} ${v.doc.issuer ?? ''}'.toLowerCase().contains(q))
        .take(60)
        .toList();
    return AlertDialog(
      title: const Text('Связать документ'),
      content: SizedBox(
        width: 520,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _linkType,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Тип связи'),
              items: [for (final e in linkTypeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _linkType = v ?? 'related'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Поиск документа', prefixIcon: Icon(Icons.search_rounded, size: 18)),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? const Center(child: Text('Подходящих документов не найдено', style: TextStyle(fontSize: 13)))
                  : ListView(
                      children: [
                        for (final v in candidates)
                          ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            selected: _targetId == v.id,
                            selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.1),
                            leading: Icon(docTypeIconData(v.doc.docType), color: v.status.color, size: 20),
                            title: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''} · ${v.status.labelRu}', style: theme.textTheme.labelSmall),
                            trailing: _targetId == v.id ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary, size: 20) : null,
                            onTap: () => setState(() => _targetId = v.id),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton.icon(
          onPressed: _targetId == null ? null : () => Navigator.of(context).pop((targetId: _targetId!, linkType: _linkType)),
          icon: const Icon(Icons.link_rounded, size: 18),
          label: const Text('Связать'),
        ),
      ],
    );
  }
}

class _NewVersionDialog extends StatefulWidget {
  const _NewVersionDialog({required this.view});
  final DocumentView view;

  @override
  State<_NewVersionDialog> createState() => _NewVersionDialogState();
}

class _NewVersionDialogState extends State<_NewVersionDialog> {
  late DateTime _issue;
  late DateTime _due;

  @override
  void initState() {
    super.initState();
    final today = dateOnly(DateTime.now());
    _issue = today;
    final oldIssue = widget.view.issueDate;
    final oldDue = widget.view.effectiveDueDate;
    final ctrl = widget.view;
    if (oldIssue != null && oldDue != null && oldDue.isAfter(oldIssue)) {
      _due = today.add(oldDue.difference(oldIssue));
    } else if (ctrl.doc.workdaysCount != null && ctrl.doc.workdaysCount! > 0 && ctrl.doc.deadlineMode == 'workdays') {
      _due = _issue.add(Duration(days: ctrl.doc.workdaysCount!));
    } else {
      _due = today.add(const Duration(days: 30));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Новая версия документа'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Будет создана новая карточка «${widget.view.title}» с сегодняшней датой выдачи. Текущая версия останется в архиве и будет связана с новой.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45)),
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await pickDateRu(context, initial: _issue, helpText: 'Дата выдачи новой версии');
                if (picked != null && mounted) setState(() => _issue = picked);
              },
              child: InputDecorator(decoration: const InputDecoration(labelText: 'Дата выдачи новой версии', prefixIcon: Icon(Icons.event_rounded, size: 18)), child: Text(formatDateLongRu(_issue))),
            ),
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await pickDateRu(context, initial: _due, helpText: 'Новый срок исполнения');
                if (picked != null && mounted) setState(() => _due = picked);
              },
              child: InputDecorator(decoration: const InputDecoration(labelText: 'Новый срок исполнения', prefixIcon: Icon(Icons.schedule_rounded, size: 18)), child: Text(formatDateLongRu(_due))),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton.icon(
          onPressed: _due.isBefore(_issue) ? null : () => Navigator.of(context).pop((issue: _issue, due: _due)),
          icon: const Icon(Icons.library_add_check_outlined, size: 18),
          label: const Text('Создать версию'),
        ),
      ],
    );
  }
}
