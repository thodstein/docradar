import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../features/reports/xlsx_exporter.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  bool _activeOnly = false;
  bool _includeDone = true;
  int _icsReminderDays = 3;
  final _pdfTitle = TextEditingController(text: 'Реестр документов DocRadar');
  String? _busyAction;
  String? _lastMessage;
  bool _lastMessageIsError = false;
  bool _lastMessageIsNeutral = false;

  void _setMessage(String? text, {bool error = false, bool neutral = false}) {
    if (!mounted) return;
    setState(() {
      _lastMessage = text;
      _lastMessageIsError = error;
      _lastMessageIsNeutral = neutral;
    });
  }

  @override
  void dispose() {
    _pdfTitle.dispose();
    super.dispose();
  }

  String _dateStamp() {
    final n = DateTime.now();
    return '${n.year}${twoDigits(n.month)}${twoDigits(n.day)}';
  }

  Future<void> _export(String action, Future<void> Function() run) async {
    if (_busyAction != null) return;
    setState(() {
      _busyAction = action;
      _lastMessage = null;
      _lastMessageIsError = false;
      _lastMessageIsNeutral = false;
    });
    try {
      await run();
    } catch (e) {
      if (mounted) {
        _setMessage(
          'Ошибка: ${e.toString().replaceFirst('Exception: ', '')}',
          error: true,
        );
        showSnack(context, 'Не удалось сформировать отчёт', error: true);
      }
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _exportXlsx(List<ReportDocumentRow> rows) async {
    final controller = AppScope.read(context);
    await _export('xlsx', () async {
      final bytes = controller.buildReportXlsx(rows);
      final name = 'DocRadar_реестр_${_dateStamp()}.xlsx';
      final ok = await saveBytesInteractive(
        fileName: name,
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Сохранить отчёт Excel',
      );
      if (mounted) {
        if (ok) {
          _setMessage('XLSX сохранён: $name (строк: ${rows.length}).');
        } else {
          _setMessage('Сохранение отменено.', neutral: true);
        }
      }
    });
  }

  Future<void> _exportPdf(List<ReportDocumentRow> rows) async {
    final controller = AppScope.read(context);
    await _export('pdf', () async {
      final title = _pdfTitle.text.trim().isEmpty
          ? 'Реестр документов DocRadar'
          : _pdfTitle.text.trim();
      final subtitle =
          'Сформировано ${formatDateLongRu(DateTime.now())} · документов: ${rows.length} · шрифты Roboto с кириллицей встроены';
      final bytes = await controller.buildReportPdf(
        rows,
        title: title,
        subtitle: subtitle,
      );
      final name = 'DocRadar_реестр_${_dateStamp()}.pdf';
      final ok = await saveBytesInteractive(
        fileName: name,
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Сохранить отчёт PDF',
      );
      if (mounted) {
        if (ok) {
          _setMessage('PDF сохранён: $name (строк: ${rows.length}).');
        } else {
          _setMessage('Сохранение отменено.', neutral: true);
        }
      }
    });
  }

  Future<void> _printPdf(List<ReportDocumentRow> rows) async {
    final controller = AppScope.read(context);
    await _export('pdf', () async {
      final title = _pdfTitle.text.trim().isEmpty
          ? 'Реестр документов DocRadar'
          : _pdfTitle.text.trim();
      final subtitle =
          'Сформировано ${formatDateLongRu(DateTime.now())} · документов: ${rows.length} · шрифты Roboto с кириллицей встроены';
      final bytes = await controller.buildReportPdf(
        rows,
        title: title,
        subtitle: subtitle,
      );
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: title);
      if (mounted) {
        _setMessage('Реестр отправлен на печать (строк: ${rows.length}).');
      }
    });
  }

  Future<void> _exportIcs(List<ReportDocumentRow> rows) async {
    final controller = AppScope.read(context);
    await _export('ics', () async {
      final content = controller.buildReportIcs(
        rows,
        reminderDaysBefore: _icsReminderDays,
      );
      final name = 'DocRadar_сроки_${_dateStamp()}.ics';
      final ok = await saveBytesInteractive(
        fileName: name,
        bytes: utf8.encode(content),
        mimeType: 'text/calendar',
        dialogTitle: 'Сохранить календарь ICS',
      );
      if (mounted) {
        final events = content.split('BEGIN:VEVENT').length - 1;
        if (ok) {
          _setMessage(
            'ICS сохранён: $name (событий: $events, напоминание за $_icsReminderDays ${pluralRu(_icsReminderDays, 'день', 'дня', 'дней')}).',
          );
        } else {
          _setMessage('Сохранение отменено.', neutral: true);
        }
      }
    });
  }

  Future<void> _exportTasksCsv() async {
    final controller = AppScope.read(context);
    await _export('csv', () async {
      final bytes = controller.buildTasksCsv();
      final name = 'DocRadar_задачи_${_dateStamp()}.csv';
      final ok = await saveBytesInteractive(
        fileName: name,
        bytes: bytes,
        mimeType: 'text/csv',
        dialogTitle: 'Сохранить список задач CSV',
      );
      if (mounted) {
        final lines = utf8
            .decode(bytes)
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .length;
        if (ok) {
          _setMessage(
            'CSV задач сохранён: $name (строк: ${lines > 0 ? lines - 1 : 0}).',
          );
        } else {
          _setMessage('Сохранение отменено.', neutral: true);
        }
      }
    });
  }

  Widget _lastMessageBanner(ThemeData theme) {
    final isError = _lastMessageIsError;
    final isNeutral = _lastMessageIsNeutral;
    final Color color;
    final Color background;
    final IconData icon;
    if (isError) {
      color = theme.colorScheme.error;
      background = theme.colorScheme.errorContainer.withValues(alpha: 0.45);
      icon = Icons.error_outline_rounded;
    } else if (isNeutral) {
      color = theme.colorScheme.onSurfaceVariant;
      background = color.withValues(alpha: 0.08);
      icon = Icons.info_outline_rounded;
    } else {
      color = DocRadarColors.trafficOk;
      background = color.withValues(alpha: 0.1);
      icon = Icons.check_circle_outline_rounded;
    }
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _lastMessage!,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final rows = controller.reportRows(
      activeOnly: _activeOnly,
      includeDone: _includeDone,
    );
    final counts = <TrafficStatus, int>{};
    for (final r in rows) {
      counts[r.status] = (counts[r.status] ?? 0) + 1;
    }
    final totalCosts = <String, double>{};
    for (final r in rows) {
      final cost = r.estimatedCost ?? 0;
      if (cost == 0) continue;
      final code = r.currency.trim().isEmpty
          ? 'RUB'
          : r.currency.trim().toUpperCase();
      totalCosts[code] = (totalCosts[code] ?? 0) + cost;
    }
    final withDue = rows.where((r) => r.dueDate != null).length;
    final overdue = counts[TrafficStatus.overdue] ?? 0;
    final active = rows
        .where(
          (r) =>
              r.status != TrafficStatus.done &&
              r.status != TrafficStatus.archived,
        )
        .length;
    final busy = _busyAction != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PageHeader(
                      title: 'Отчёты и выгрузки',
                      subtitle: 'Excel (XLSX), PDF с кириллицей, календарь ICS со сроками и CSV задач — всё формируется офлайн на устройстве',
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _MiniMetric(
                          label: 'В отчёте',
                          value: '${rows.length}',
                          icon: Icons.table_rows_rounded,
                          color: DocRadarColors.petrol,
                        ),
                        _MiniMetric(
                          label: 'Активных',
                          value: '$active',
                          icon: Icons.timelapse_rounded,
                          color: DocRadarColors.trafficInProgress,
                        ),
                        _MiniMetric(
                          label: 'Просрочено',
                          value: '$overdue',
                          icon: Icons.error_rounded,
                          color: DocRadarColors.trafficOverdue,
                        ),
                        _MiniMetric(
                          label: 'Со сроком',
                          value: '$withDue',
                          icon: Icons.event_available_rounded,
                          color: DocRadarColors.trafficOk,
                        ),
                        _MiniMetric(
                          label: 'Оценочная стоимость',
                          value: formatCurrencyTotals(totalCosts),
                          icon: Icons.payments_outlined,
                          color: DocRadarColors.petrol,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AdaptiveTwoPane(
                      breakpoint: 1000,
                      leftFlex: 5,
                      rightFlex: 6,
                      left: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionCard(
                            title: 'Состав отчёта',
                            subtitle:
                                'Настройте фильтры и выберите формат выгрузки',
                            icon: Icons.tune_rounded,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                    'Только активные документы',
                                  ),
                                  subtitle: const Text(
                                    'Исключить исполненные и архивные',
                                  ),
                                  value: _activeOnly,
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() => _activeOnly = v),
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Включать исполненные'),
                                  subtitle: const Text(
                                    'Добавить документы со статусом «Исполнено»',
                                  ),
                                  value: _includeDone,
                                  onChanged: busy || _activeOnly
                                      ? null
                                      : (v) => setState(() => _includeDone = v),
                                ),
                                const Divider(),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: _pdfTitle,
                                  enabled: !busy,
                                  decoration: const InputDecoration(
                                    labelText: 'Заголовок PDF-отчёта',
                                    prefixIcon: Icon(
                                      Icons.title_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'Напоминание в календаре ICS',
                                      ),
                                    ),
                                    DropdownButton<int>(
                                      value: _icsReminderDays,
                                      items: const [
                                        DropdownMenuItem(
                                          value: 1,
                                          child: Text('за 1 день'),
                                        ),
                                        DropdownMenuItem(
                                          value: 3,
                                          child: Text('за 3 дня'),
                                        ),
                                        DropdownMenuItem(
                                          value: 7,
                                          child: Text('за 7 дней'),
                                        ),
                                        DropdownMenuItem(
                                          value: 14,
                                          child: Text('за 14 дней'),
                                        ),
                                      ],
                                      onChanged: busy
                                          ? null
                                          : (v) => setState(
                                              () => _icsReminderDays = v ?? 3,
                                            ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Excel',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: busy || rows.isEmpty
                                        ? null
                                        : () => _exportXlsx(rows),
                                    icon: busy && _busyAction == 'xlsx'
                                        ? const _Spinner()
                                        : const Icon(
                                            Icons.grid_on_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      busy && _busyAction == 'xlsx'
                                          ? 'Формирование XLSX…'
                                          : 'Скачать XLSX (реестр)',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'PDF',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: busy || rows.isEmpty
                                        ? null
                                        : () => _exportPdf(rows),
                                    icon: busy && _busyAction == 'pdf'
                                        ? const _Spinner()
                                        : const Icon(
                                            Icons.picture_as_pdf_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      busy && _busyAction == 'pdf'
                                          ? 'Сборка PDF…'
                                          : 'Скачать PDF (реестр)',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: busy || rows.isEmpty
                                        ? null
                                        : () => _printPdf(rows),
                                    icon: const Icon(
                                      Icons.print_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Печать реестра (PDF)'),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'Календарь и задачи',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: busy || rows.isEmpty
                                          ? null
                                          : () => _exportIcs(rows),
                                      icon: busy && _busyAction == 'ics'
                                          ? const _Spinner()
                                          : const Icon(
                                              Icons.event_rounded,
                                              size: 18,
                                            ),
                                      label: Text(
                                        busy && _busyAction == 'ics'
                                            ? 'Формирование ICS…'
                                            : 'Календарь ICS',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: busy ? null : _exportTasksCsv,
                                      icon: busy && _busyAction == 'csv'
                                          ? const _Spinner()
                                          : const Icon(
                                              Icons.checklist_rounded,
                                              size: 18,
                                            ),
                                      label: Text(
                                        busy && _busyAction == 'csv'
                                            ? 'Формирование CSV…'
                                            : 'Задачи CSV',
                                      ),
                                    ),
                                  ],
                                ),
                                if (_lastMessage != null) ...[
                                  const SizedBox(height: 12),
                                  _lastMessageBanner(theme),
                                ],
                                const SizedBox(height: 12),
                                Text(
                                  'Файлы сохраняются вне зашифрованного хранилища и не защищены паролем. Передавайте их по защищённым каналам и удаляйте после использования. Для отправки контрагенту с скрытием персональных данных используйте «PDF-пакет» с безопасным вычёркиванием.',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      right: SectionCard(
                        title: 'Предпросмотр · ${rows.length}',
                        subtitle: 'Строки, которые попадут в файлы',
                        icon: Icons.preview_rounded,
                        child: rows.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 20),
                                child: EmptyState(
                                  icon: Icons.insert_chart_outlined_rounded,
                                  title: 'Нет данных для отчёта',
                                  message: 'Измените фильтры или добавьте документы в реестр. Документы из «Входящих» в отчёт не попадают, пока вы не перенесёте их в реестр.',
                                ),
                              )
                            : Column(
                                children: [
                                  for (
                                    var i = 0;
                                    i < rows.length && i < 60;
                                    i++
                                  ) ...[
                                    _ReportRowTile(row: rows[i]),
                                    if (i < rows.length - 1 && i < 59)
                                      const Divider(height: 1),
                                  ],
                                  if (rows.length > 60)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Text(
                                        'Показаны первые 60 строк. В файл попадут все ${rows.length} строк.',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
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

class _Spinner extends StatelessWidget {
  const _Spinner();
  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 16,
    height: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 170),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SoftIcon(icon: icon, color: color, size: 32),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReportRowTile extends StatelessWidget {
  const _ReportRowTile({required this.row});
  final ReportDocumentRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SoftIcon(
            icon: docTypeIconData(row.docType),
            color: row.status.color,
            size: 36,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    docTypeTitle(row.docType),
                    if (row.docNumber.isNotEmpty) '№ ${row.docNumber}',
                    if (row.ownerName.isNotEmpty) row.ownerName,
                    if (row.issueDate != null)
                      'выдан ${formatDate(row.issueDate)}',
                    if (row.dueDate != null) 'срок ${formatDate(row.dueDate)}',
                  ].join(' · '),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              StatusPill(status: row.status, compact: true),
              if (row.daysLeft != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    row.daysLeft! < 0
                        ? 'просрочено ${-row.daysLeft!} дн.'
                        : '${daysLeftRu(row.daysLeft!)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: row.status.color,
                      fontWeight: FontWeight.w700,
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
