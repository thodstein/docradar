import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/utils/dr_date.dart';
import 'xlsx_exporter.dart';

/// Exports selected deadlines and reminders to RFC 5545 iCalendar (.ics).
class IcsExporter {
  const IcsExporter._();

  static String build(List<ReportDocumentRow> rows, {DateTime? generatedAt, int reminderDaysBefore = 3}) {
    final now = (generatedAt ?? DateTime.now()).toUtc();
    final stamp = '${now.year}${twoDigits(now.month)}${twoDigits(now.day)}T${twoDigits(now.hour)}${twoDigits(now.minute)}${twoDigits(now.second)}Z';
    final b = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//DocRadar//Local Deadline Tracker//RU')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('METHOD:PUBLISH')
      ..writeln('X-WR-CALNAME:DocRadar — сроки документов');
    for (final row in rows) {
      final due = row.dueDate;
      if (due == null) continue;
      final end = addCalendarDays(due, 1);
      final summary = '${row.status.emoji} ${row.title}${row.docNumber.isEmpty ? '' : ' № ${row.docNumber}'}';
      final description = [
        'Тип: ${row.docTypeRu}',
        if (row.category.isNotEmpty) 'Категория: ${row.category}',
        if (row.ownerName.isNotEmpty) 'Владелец: ${row.ownerName}',
        if (row.issuer.isNotEmpty) 'Орган / контрагент: ${row.issuer}',
        if (row.physicalLocation.isNotEmpty) 'Оригинал: ${row.physicalLocation}',
        'Статус DocRadar: ${row.status.labelRu}',
        'Создано локально приложением DocRadar',
      ].join('\n');
      b
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:${_uid(row, due)}@docradar.local')
        ..writeln('DTSTAMP:$stamp')
        ..writeln('DTSTART;VALUE=DATE:${_icsDate(due)}')
        ..writeln('DTEND;VALUE=DATE:${_icsDate(end)}')
        ..writeln('SUMMARY:${_escape(summary)}')
        ..writeln('DESCRIPTION:${_escape(description)}')
        ..writeln('CATEGORIES:${_escape(row.category.isEmpty ? 'DocRadar' : row.category)}')
        ..writeln('TRANSP:TRANSPARENT')
        ..writeln('BEGIN:VALARM')
        ..writeln('ACTION:DISPLAY')
        ..writeln('DESCRIPTION:${_escape('DocRadar: срок по документу «${row.title}»')}')
        ..writeln('TRIGGER:-P${reminderDaysBefore.clamp(0, 365)}D')
        ..writeln('END:VALARM')
        ..writeln('END:VEVENT');
    }
    b.writeln('END:VCALENDAR');
    // RFC 5545 requires CRLF line endings on every platform.
    return b.toString().replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
  }

  static String _icsDate(DateTime d) => '${d.year}${twoDigits(d.month)}${twoDigits(d.day)}';

  static String _uid(ReportDocumentRow row, DateTime due) {
    final raw = '${row.title}|${row.docNumber}|${_icsDate(due)}'.toLowerCase().replaceAll(RegExp(r'[^a-zа-яё0-9]+'), '-');
    var hash = 0;
    for (final c in raw.codeUnits) {
      hash = ((hash * 31) + c) & 0x7FFFFFFF;
    }
    return 'dr-${_icsDate(due)}-$hash';
  }

  static String _escape(String input) => input
      .replaceAll('\\', '\\\\')
      .replaceAll('\n', '\\n')
      .replaceAll(',', '\\,')
      .replaceAll(';', '\\;');
}
