import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/dr_date.dart';
import '../../data/document_repository.dart';
import '../../services/report_service.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Global activity journal (audit log) across the whole vault: every status
/// change, deadline extension, custody change, OCR run, comment and export is
/// recorded append-only and synced between devices.
class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  final _query = TextEditingController();
  List<AuditEntry> _entries = const [];
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final controller = AppScope.read(context);
    if (!controller.isUnlocked) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await controller.repo.recentAudit(limit: 800);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Не удалось загрузить журнал: $e';
          _loading = false;
        });
      }
    }
  }

  List<AuditReportRow> _exportRows(
    List<AuditEntry> entries,
    Map<String, String> titles,
  ) {
    return [
      for (final e in entries)
        AuditReportRow(
          at: DateTime.fromMillisecondsSinceEpoch(e.createdAt),
          documentTitle: titles[e.documentId] ?? 'Документ удалён',
          event: VaultRepository.auditLabel(e.eventType),
          details: _payloadSummary(e),
        ),
    ];
  }

  Future<void> _export(
    List<AuditEntry> entries,
    Map<String, String> titles, {
    required bool xlsx,
  }) async {
    if (_exporting || entries.isEmpty) return;
    setState(() => _exporting = true);
    try {
      final rows = _exportRows(entries, titles);
      final stamp = formatIsoDate(DateTime.now()).replaceAll('-', '');
      final bytes = xlsx
          ? const ReportService().buildAuditXlsx(rows)
          : const ReportService().buildAuditCsv(rows);
      final ok = await saveBytesInteractive(
        fileName: 'Журнал_DocRadar_$stamp.${xlsx ? 'xlsx' : 'csv'}',
        bytes: bytes,
        mimeType: xlsx
            ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
            : 'text/csv',
        dialogTitle: xlsx
            ? 'Сохранить журнал в Excel'
            : 'Сохранить журнал в CSV',
      );
      if (mounted)
        showSnack(
          context,
          ok
              ? 'Журнал экспортирован (${rows.length} записей).'
              : 'Сохранение отменено.',
        );
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось экспортировать журнал: $e', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _payloadSummary(AuditEntry e) {
    try {
      final raw = jsonDecode(e.payloadJson);
      if (raw is! Map) return '';
      final parts = <String>[];
      for (final entry in raw.entries) {
        final key = entry.key.toString();
        if (key == 'hlc_updated_at' || key == 'origin_device_id' || key == 'id')
          continue;
        final value = entry.value;
        if (value == null || value == '') continue;
        var text = value.toString();
        if (text.length > 70) text = '${text.substring(0, 70)}…';
        parts.add('$key: $text');
        if (parts.length >= 4) break;
      }
      return parts.join(' · ');
    } catch (_) {
      return '';
    }
  }

  IconData _iconFor(String eventType) => switch (eventType) {
    'created' || 'received' => Icons.add_circle_outline_rounded,
    'deleted' => Icons.delete_outline_rounded,
    'restored' => Icons.restore_rounded,
    'status_changed' => Icons.flag_outlined,
    'due_date_changed' => Icons.event_rounded,
    'attachment_added' => Icons.attach_file_rounded,
    'attachment_removed' => Icons.remove_circle_outline_rounded,
    'ocr_done' || 'ocr_applied' => Icons.document_scanner_outlined,
    'item_added' => Icons.playlist_add_rounded,
    'item_done' || 'item_reopened' => Icons.checklist_rounded,
    'deadline_extended' => Icons.more_time_rounded,
    'closed' || 'recurring_done' => Icons.mark_email_read_outlined,
    'custody_changed' => Icons.swap_horiz_rounded,
    'comment' => Icons.chat_bubble_outline_rounded,
    'exported' || 'bundle_export' => Icons.folder_zip_outlined,
    'linked' || 'unlinked' => Icons.link_rounded,
    _ => Icons.history_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final titles = <String, String>{};
    for (final v in controller.visibleViews) {
      titles[v.id] = v.title;
    }
    for (final v in controller.trashedViews) {
      titles[v.id] = v.title;
    }
    final visibleEntries = _entries
        .where((e) => titles.containsKey(e.documentId))
        .toList();
    final q = _query.text.trim().toLowerCase();
    final entries = q.isEmpty
        ? visibleEntries
        : visibleEntries.where((e) {
            final title = titles[e.documentId] ?? '';
            final label = VaultRepository.auditLabel(e.eventType);
            return title.toLowerCase().contains(q) ||
                label.toLowerCase().contains(q) ||
                e.eventType.toLowerCase().contains(q) ||
                (e.payloadJson.toLowerCase().contains(q));
          }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Журнал действий',
                      subtitle: 'Все события по документам хранилища: изменение сроков, статусов, пунктов предписаний, вложений, OCR, выдачи оригиналов и экспорта',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _loading || _exporting || entries.isEmpty
                              ? null
                              : () => _export(entries, titles, xlsx: true),
                          icon: const Icon(Icons.table_view_outlined, size: 18),
                          label: const Text('XLSX'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _loading || _exporting || entries.isEmpty
                              ? null
                              : () => _export(entries, titles, xlsx: false),
                          icon: const Icon(
                            Icons.description_outlined,
                            size: 18,
                          ),
                          label: const Text('CSV'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _loading ? null : _load,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Обновить'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _query,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 19,
                              ),
                              hintText:
                                  'Поиск по документу, событию или деталям…',
                              isDense: true,
                              suffixIcon: q.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Очистить',
                                      onPressed: () {
                                        _query.clear();
                                        setState(() {});
                                      },
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Записей: ${entries.length} из ${_entries.length}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (entries.isEmpty)
                      SectionCard(
                        title: 'Журнал пуст',
                        icon: Icons.history_toggle_off_rounded,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            _entries.isEmpty
                                ? 'События появятся здесь, как только вы создадите или измените документ.'
                                : 'По заданному запросу ничего не найдено.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < entries.length; i++) ...[
                              _AuditTile(
                                entry: entries[i],
                                title: titles[entries[i].documentId],
                                summary: _payloadSummary(entries[i]),
                                icon: _iconFor(entries[i].eventType),
                                onTap: titles.containsKey(entries[i].documentId)
                                    ? () => context.go(
                                        '/doc/${entries[i].documentId}',
                                      )
                                    : null,
                              ),
                              if (i < entries.length - 1)
                                const Divider(height: 1),
                            ],
                          ],
                        ),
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

class _AuditTile extends StatelessWidget {
  const _AuditTile({
    required this.entry,
    required this.title,
    required this.summary,
    required this.icon,
    this.onTap,
  });
  final AuditEntry entry;
  final String? title;
  final String summary;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final at = DateTime.fromMillisecondsSinceEpoch(entry.createdAt);
    final label = VaultRepository.auditLabel(entry.eventType);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SoftIcon(icon: icon, size: 34, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title ?? 'Документ удалён из хранилища',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${formatDate(at)} ${twoDigits(at.hour)}:${twoDigits(at.minute)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (onTap != null)
              const Padding(
                padding: EdgeInsets.only(left: 6, top: 2),
                child: Icon(Icons.chevron_right_rounded, size: 20),
              ),
          ],
        ),
      ),
    );
  }
}
