import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../features/reports/xlsx_exporter.dart';
import '../widgets/common.dart';
import '../widgets/new_document_dialog.dart';
import '../widgets/pickers.dart';

/// Control Matrix (Pivot): rows are owners / employees / objects, columns are
/// document types, and each cell shows the due date of the most relevant
/// document painted with its traffic-light color. Empty cells create a new
/// document pre-filled with that owner and document type (spec §7).
class ControlMatrixScreen extends StatefulWidget {
  const ControlMatrixScreen({super.key});

  @override
  State<ControlMatrixScreen> createState() => _ControlMatrixScreenState();
}

class _MatrixRow {
  _MatrixRow(this.owner, this.cells);
  final String owner;
  final Map<String, List<DocumentView>> cells;
}

class _ControlMatrixScreenState extends State<ControlMatrixScreen> {
  bool _working = false;
  String? _message;

  static const _canonicalTypes = [
    'standard',
    'prescription',
    'correspondence',
    'contract',
    'recurring',
  ];

  String _dateStamp() {
    final n = DateTime.now();
    return '${n.year}${twoDigits(n.month)}${twoDigits(n.day)}';
  }

  int _rank(DocumentView v) {
    final active =
        v.status != TrafficStatus.done && v.status != TrafficStatus.archived;
    final sev = switch (v.status) {
      TrafficStatus.overdue => 0,
      TrafficStatus.critical => 1,
      TrafficStatus.warning => 2,
      TrafficStatus.inProgress => 3,
      TrafficStatus.ok => 4,
      TrafficStatus.done => 0,
      TrafficStatus.archived => 1,
    };
    return (active ? 0 : 10) + sev;
  }

  DocumentView? _pickBest(List<DocumentView> docs) {
    if (docs.isEmpty) return null;
    final sorted = [...docs]
      ..sort((a, b) {
        final r = _rank(a).compareTo(_rank(b));
        if (r != 0) return r;
        final da = a.effectiveDueDate;
        final db = b.effectiveDueDate;
        if (da != null && db != null) return da.compareTo(db);
        if (da != null) return -1;
        if (db != null) return 1;
        return b.doc.updatedAt.compareTo(a.doc.updatedAt);
      });
    return sorted.first;
  }

  List<DocumentView> _matrixDocs(List<DocumentView> views) =>
      views.where((v) => v.doc.isDeleted == 0 && !v.isInbox).toList();

  List<_MatrixRow> _buildRows(List<DocumentView> docs) {
    final byOwner = <String, Map<String, List<DocumentView>>>{};
    for (final v in docs) {
      final owner = v.ownerLabel;
      final type = v.doc.docType;
      byOwner.putIfAbsent(owner, () => {}).putIfAbsent(type, () => []).add(v);
    }
    final rows = byOwner.entries.map((e) => _MatrixRow(e.key, e.value)).toList()
      ..sort((a, b) {
        if (a.owner == '—') return 1;
        if (b.owner == '—') return -1;
        return a.owner.toLowerCase().compareTo(b.owner.toLowerCase());
      });
    return rows;
  }

  List<String> _buildColumns(List<DocumentView> docs) {
    final present = docs.map((v) => v.doc.docType).toSet();
    final ordered = <String>[
      for (final t in _canonicalTypes)
        if (present.contains(t)) t,
      for (final t
          in present.where((t) => !_canonicalTypes.contains(t)).toList()
            ..sort())
        t,
    ];
    return ordered;
  }

  Future<void> _openOrCreate(
    String owner,
    String docType,
    DocumentView? existing,
  ) async {
    if (existing != null) {
      context.go('/doc/${existing.id}');
      return;
    }
    final created = await showNewDocumentDialog(
      context,
      initialOwner: owner == '—' ? null : owner,
      initialDocType: docType,
    );
    if (created != null && mounted) {
      context.go('/doc/${created.id}');
    }
  }

  Future<void> _exportMatrix(
    List<_MatrixRow> rows,
    List<String> columns,
    String title,
  ) async {
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      final cells = <List<ReportMatrixCell?>>[];
      for (final row in rows) {
        final line = <ReportMatrixCell?>[];
        for (final col in columns) {
          final best = _pickBest(row.cells[col] ?? const []);
          line.add(
            best == null
                ? null
                : ReportMatrixCell(
                    status: best.status,
                    dueDate: best.effectiveDueDate,
                    title: best.title,
                    daysLeft: best.daysLeft,
                  ),
          );
        }
        cells.add(line);
      }
      final bytes = XlsxExporter.buildMatrixWorkbook(
        rowLabels: rows.map((r) => r.owner).toList(),
        columnLabels: columns.map(docTypeTitle).toList(),
        cells: cells,
        title: title,
      );
      final ok = await saveBytesInteractive(
        fileName: 'Матрица_контроля_${_dateStamp()}.xlsx',
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Сохранить матрицу контроля (Excel)',
      );
      if (mounted) {
        setState(
          () => _message = ok
              ? 'Матрица сохранена в файл XLSX (светофор и сводка сохранены).'
              : 'Сохранение отменено.',
        );
      }
    } catch (e) {
      if (mounted)
        setState(() => _message = 'Не удалось сформировать XLSX: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Color _statusColor(TrafficStatus s) => switch (s) {
    TrafficStatus.overdue => DocRadarColors.trafficOverdue,
    TrafficStatus.critical => DocRadarColors.trafficWarning,
    TrafficStatus.warning => DocRadarColors.trafficWarning,
    TrafficStatus.inProgress => DocRadarColors.trafficInProgress,
    TrafficStatus.ok => DocRadarColors.trafficOk,
    TrafficStatus.done ||
    TrafficStatus.archived => DocRadarColors.trafficNeutral,
  };

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final docs = _matrixDocs(controller.activeViews);
    final rows = _buildRows(docs);
    final columns = _buildColumns(docs);
    final busy = _working || controller.busy;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Матрица контроля',
                      subtitle: 'Сводная таблица «Владелец × Вид документа»: сроки окончания с цветом светофора. Клик по ячейке открывает документ или создаёт новый с предзаполненными полями',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: busy || rows.isEmpty
                              ? null
                              : () => _exportMatrix(
                                  rows,
                                  columns,
                                  'Матрица контроля',
                                ),
                          icon: const Icon(Icons.table_view_outlined, size: 18),
                          label: const Text('Экспорт в Excel'),
                        ),
                        FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () async => showNewDocumentDialog(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Документ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_message != null) ...[
                      Builder(
                        builder: (context) {
                          final isError = _message!.startsWith('Не удалось');
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (isError
                                          ? DocRadarColors.trafficOverdue
                                          : DocRadarColors.trafficOk)
                                      .withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _message!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        for (final s in const [
                          TrafficStatus.overdue,
                          TrafficStatus.critical,
                          TrafficStatus.warning,
                          TrafficStatus.inProgress,
                          TrafficStatus.ok,
                        ])
                          _LegendChip(color: _statusColor(s), label: s.labelRu),
                        const _LegendChip(
                          color: DocRadarColors.trafficNeutral,
                          label: 'отсутствует',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (rows.isEmpty || columns.isEmpty)
                      SectionCard(
                        title: 'Пока нечего показать',
                        icon: Icons.grid_on_rounded,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Добавьте документы с указанным владельцем в реестре — они появятся в матрице по строкам (владелец) и столбцам (вид документа).',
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
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _headerRow(theme, columns),
                              const Divider(height: 1),
                              for (var r = 0; r < rows.length; r++) ...[
                                _bodyRow(context, theme, rows[r], columns),
                                if (r < rows.length - 1)
                                  const Divider(height: 1),
                              ],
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

  Widget _headerRow(ThemeData theme, List<String> columns) {
    return Container(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      child: Row(
        children: [
          SizedBox(
            width: 220,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Text(
                'Владелец / Вид документа',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          for (final col in columns)
            SizedBox(
              width: 148,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 12,
                ),
                child: Text(
                  docTypeTitle(col),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _bodyRow(
    BuildContext context,
    ThemeData theme,
    _MatrixRow row,
    List<String> columns,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 220,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          alignment: Alignment.centerLeft,
          child: Text(
            row.owner,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final col in columns)
          _cell(context, theme, row.owner, col, row.cells[col] ?? const []),
      ],
    );
  }

  Widget _cell(
    BuildContext context,
    ThemeData theme,
    String owner,
    String docType,
    List<DocumentView> docs,
  ) {
    final best = _pickBest(docs);
    final due = best?.effectiveDueDate;
    final color = best == null
        ? theme.colorScheme.outlineVariant
        : _statusColor(best.status);
    final bg = best == null
        ? theme.colorScheme.surface
        : color.withValues(alpha: 0.16);
    final label = best == null
        ? '—'
        : due != null
        ? formatDate(due)
        : 'бессрочно';
    final tooltip = best == null
        ? 'Создать: ${docTypeTitle(docType)} · $owner'
        : '${best.title} · ${best.status.labelRu} · ${best.daysLeft} дн.${docs.length > 1 ? ' · всего документов: ${docs.length}' : ''}';
    return SizedBox(
      width: 148,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Tooltip(
          message: tooltip,
          waitDuration: const Duration(milliseconds: 350),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _openOrCreate(owner, docType, best),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: best == null
                        ? theme.colorScheme.outlineVariant
                        : color.withValues(alpha: 0.55),
                  ),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: best == null
                            ? theme.colorScheme.onSurfaceVariant
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                    if (best != null && docs.length > 1)
                      Text(
                        'всего: ${docs.length}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (best == null)
                      Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: color),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
