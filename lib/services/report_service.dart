import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/calendar/traffic_light_evaluator.dart';
import '../data/models.dart';
import '../features/reports/ics_exporter.dart';
import '../features/reports/pdf_report_builder.dart';
import '../features/reports/xlsx_exporter.dart';
import 'font_service.dart';

/// Flattened audit-log row consumed by the journal XLSX/CSV exporter.
class AuditReportRow {
  const AuditReportRow({
    required this.at,
    required this.documentTitle,
    required this.event,
    required this.details,
  });
  final DateTime at;
  final String documentTitle;
  final String event;
  final String details;
}

/// Builds report rows from enriched document views and exports XLSX / PDF /
/// ICS (calendar) files.
class ReportService {
  const ReportService();

  static List<ReportDocumentRow> rowsFromViews(
    List<DocumentView> views, {
    bool activeOnly = false,
    bool includeDone = true,
  }) {
    final rows = <ReportDocumentRow>[];
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      if (activeOnly && !v.status.isActive) continue;
      if (!includeDone && v.status == TrafficStatus.done) continue;
      rows.add(
        ReportDocumentRow(
          title: v.title,
          docType: v.docTypeRu,
          status: v.status,
          docNumber: v.doc.docNumber ?? '',
          issueDate: v.issueDate,
          dueDate: v.effectiveDueDate,
          ownerName: v.doc.ownerName ?? '',
          issuer: v.doc.issuer ?? '',
          category: v.doc.category ?? '',
          physicalLocation: v.doc.physicalLocation ?? '',
          estimatedCost: v.effectiveCost,
          currency: v.effectiveCurrency,
          tags: v.tagsLine,
          notes: v.doc.notes ?? '',
          workspaceName: v.workspace.name,
          daysLeft: v.effectiveDueDate == null ? null : v.traffic.daysLeft,
          submitByDate: v.traffic.submitByDate,
          custodyHolder: v.doc.custodyHolder ?? '',
          custodyReturnDue: msToDateOrNull(v.doc.custodyReturnDue),
        ),
      );
    }
    return rows;
  }

  Uint8List buildXlsx(List<ReportDocumentRow> rows, {DateTime? generatedAt}) =>
      XlsxExporter.buildDocumentsWorkbook(rows, generatedAt: generatedAt);

  Future<Uint8List> buildPdf(
    List<ReportDocumentRow> rows, {
    String title = 'Реестр документов DocRadar',
    String subtitle = '',
    DateTime? generatedAt,
  }) async {
    final fonts = await FontService.load();
    return PdfReportBuilder.buildDocumentReport(
      rows,
      fonts: fonts,
      title: title,
      subtitle: subtitle,
      generatedAt: generatedAt,
    );
  }

  String buildIcs(
    List<ReportDocumentRow> rows, {
    DateTime? generatedAt,
    int reminderDaysBefore = 3,
  }) => IcsExporter.build(
    rows,
    generatedAt: generatedAt,
    reminderDaysBefore: reminderDaysBefore,
  );

  /// Active reminders / tasks as CSV (UTF-8 with BOM for Excel compatibility).
  Uint8List buildTasksCsv(List<DocumentView> views) {
    final b = StringBuffer('\uFEFF');
    b.writeln(
      'Документ;Тип;Статус;Срок;Дней осталось;Владелец;Пункт;Исполнитель;Срок пункта;Статус пункта',
    );
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      final items = v.actionItems.where((a) => a.isDeleted == 0).toList();
      if (items.isEmpty) {
        b.writeln(
          [
            esc(v.title),
            esc(v.docTypeRu),
            esc(v.status.labelRu),
            esc(v.effectiveDueDate == null ? '' : _fmt(v.effectiveDueDate!)),
            v.effectiveDueDate == null ? '' : '${v.traffic.daysLeft}',
            esc(v.doc.ownerName ?? ''),
            '',
            '',
            '',
            '',
          ].join(';'),
        );
      } else {
        for (final a in items) {
          b.writeln(
            [
              esc(v.title),
              esc(v.docTypeRu),
              esc(v.status.labelRu),
              esc(v.effectiveDueDate == null ? '' : _fmt(v.effectiveDueDate!)),
              v.effectiveDueDate == null ? '' : '${v.traffic.daysLeft}',
              esc(v.doc.ownerName ?? ''),
              esc('${a.itemNumber ?? ''} ${a.description}'),
              esc(a.assignee ?? ''),
              esc(_fmt(msToDateOrNull(a.dueDate) ?? DateTime.now())),
              esc(a.status == 'done' ? 'Исполнено' : 'Ожидает'),
            ].join(';'),
          );
        }
      }
    }
    return Uint8List.fromList(utf8.encode(b.toString()));
  }

  /// Flattened audit-log row for XLSX / CSV export.
  Uint8List buildAuditXlsx(
    List<AuditReportRow> rows, {
    DateTime? generatedAt,
  }) => XlsxExporter.buildTableWorkbook(
    sheetName: 'Журнал',
    headers: const ['Дата и время', 'Документ', 'Событие', 'Детали'],
    rows: [
      for (final r in rows)
        [formatDateTime(r.at), r.documentTitle, r.event, r.details],
    ],
    columnWidths: const [20, 36, 30, 60],
    title: 'Журнал действий DocRadar',
    generatedAt: generatedAt,
  );

  /// Audit journal as CSV (UTF-8 with BOM, `;` separator for Excel).
  Uint8List buildAuditCsv(List<AuditReportRow> rows) {
    final b = StringBuffer('\uFEFF');
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    b.writeln(
      ['Дата и время', 'Документ', 'Событие', 'Детали'].map(esc).join(';'),
    );
    for (final r in rows) {
      b.writeln(
        [
          formatDateTime(r.at),
          r.documentTitle,
          r.event,
          r.details,
        ].map(esc).join(';'),
      );
    }
    return Uint8List.fromList(utf8.encode(b.toString()));
  }

  static String formatDateTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  static String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  Future<File> writeFile(String path, List<int> bytes) async {
    final f = File(path);
    if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }
}

DateTime? msToDateOrNull(int? ms) {
  if (ms == null) return null;
  final utc = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  return DateTime(utc.year, utc.month, utc.day);
}
