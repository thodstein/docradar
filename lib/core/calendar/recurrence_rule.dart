import '../utils/dr_date.dart';

/// Parser and arithmetic for the subset of RFC 5545 RRULE used by DocRadar:
/// `FREQ=DAILY|WEEKLY|MONTHLY|YEARLY`, `INTERVAL`, optional `BYMONTHDAY`,
/// `BYMONTH` and `UNTIL`.
class RecurrenceRule {
  const RecurrenceRule({
    required this.freq,
    this.interval = 1,
    this.byMonthDay,
    this.byMonth,
    this.until,
  });

  final String freq; // DAILY, WEEKLY, MONTHLY, YEARLY
  final int interval;
  final int? byMonthDay;
  final int? byMonth;
  final DateTime? until;

  static const presets = <String, String>{
    'Ежемесячно': 'FREQ=MONTHLY;INTERVAL=1',
    'Раз в квартал': 'FREQ=MONTHLY;INTERVAL=3',
    'Раз в полгода': 'FREQ=MONTHLY;INTERVAL=6',
    'Ежегодно': 'FREQ=YEARLY;INTERVAL=1',
    'Раз в 2 года': 'FREQ=YEARLY;INTERVAL=2',
    'Еженедельно': 'FREQ=WEEKLY;INTERVAL=1',
  };

  static RecurrenceRule parse(String? raw) {
    final rule = (raw ?? '').trim().toUpperCase();
    if (rule.isEmpty) return const RecurrenceRule(freq: 'YEARLY', interval: 1);
    final parts = <String, String>{};
    for (final segment in rule.replaceFirst('RRULE:', '').split(';')) {
      final kv = segment.split('=');
      if (kv.length == 2) parts[kv[0].trim()] = kv[1].trim();
    }
    final freq = switch (parts['FREQ']) {
      'DAILY' => 'DAILY',
      'WEEKLY' => 'WEEKLY',
      'MONTHLY' => 'MONTHLY',
      _ => 'YEARLY',
    };
    final interval = int.tryParse(parts['INTERVAL'] ?? '') ?? 1;
    return RecurrenceRule(
      freq: freq,
      interval: interval < 1 ? 1 : interval,
      byMonthDay: int.tryParse(parts['BYMONTHDAY'] ?? ''),
      byMonth: int.tryParse(parts['BYMONTH'] ?? ''),
      until: _parseUntil(parts['UNTIL']),
    );
  }

  static DateTime? _parseUntil(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return null;
    final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(value);
    if (compact != null) {
      return DateTime(
        int.parse(compact.group(1)!),
        int.parse(compact.group(2)!),
        int.parse(compact.group(3)!),
      );
    }
    return parseRuDate(value);
  }

  /// Returns the next due date after [currentDue], skipping occurrences that
  /// are still on or before [completedAt] (e.g. after a long delay). Returns
  /// `null` when the series has ended (`UNTIL` is in the past).
  DateTime? nextOccurrence(DateTime currentDue, {DateTime? completedAt}) {
    var candidate = _advance(currentDue);
    if (completedAt != null) {
      var guard = 0;
      while (!candidate.isAfter(dateOnly(completedAt)) && guard < 2400) {
        candidate = _advance(candidate);
        guard++;
      }
    }
    if (until != null) {
      final u = dateOnly(until!);
      if (candidate.isAfter(u)) return null;
    }
    return candidate;
  }

  DateTime _advance(DateTime from) {
    switch (freq) {
      case 'DAILY':
        return addCalendarDays(from, interval);
      case 'WEEKLY':
        return addCalendarDays(from, 7 * interval);
      case 'MONTHLY':
        if (byMonth != null) {
          return _addMonthsAligned(from, interval, month: byMonth!, preferredDay: byMonthDay);
        }
        return _addMonths(from, interval, preferredDay: byMonthDay);
      default:
        final months = 12 * interval;
        if (byMonth != null) {
          return _addMonthsAligned(from, months, month: byMonth!, preferredDay: byMonthDay);
        }
        return _addMonths(from, months, preferredDay: byMonthDay);
    }
  }

  static DateTime _addMonthsAligned(DateTime from, int months, {required int month, int? preferredDay}) {
    final target = _addMonths(from, months, preferredDay: preferredDay);
    final m = month.clamp(1, 12);
    final year = target.month > m && months < 12 ? target.year + 1 : target.year;
    final lastDay = DateTime(year, m + 1, 0).day;
    final day = ((preferredDay ?? from.day)).clamp(1, lastDay);
    return DateTime(year, m, day);
  }

  static DateTime _addMonths(DateTime from, int months, {int? preferredDay}) {
    final monthIndex = from.month - 1 + months;
    final year = from.year + monthIndex ~/ 12;
    final month = monthIndex % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = ((preferredDay ?? from.day)).clamp(1, lastDay);
    return DateTime(year, month, day);
  }

  String toRRule({DateTime? untilDate}) {
    final buffer = StringBuffer('FREQ=$freq;INTERVAL=$interval');
    if (byMonthDay != null) buffer.write(';BYMONTHDAY=$byMonthDay');
    if (byMonth != null) buffer.write(';BYMONTH=$byMonth');
    final u = untilDate ?? until;
    if (u != null) buffer.write(';UNTIL=${u.year}${twoDigits(u.month)}${twoDigits(u.day)}');
    return buffer.toString();
  }

  String describeRu() {
    final base = switch (freq) {
      'DAILY' => interval == 1 ? 'Ежедневно' : 'Каждые $interval дн.',
      'WEEKLY' => interval == 1 ? 'Еженедельно' : 'Каждые $interval нед.',
      'MONTHLY' => switch (interval) {
          1 => 'Ежемесячно',
          3 => 'Раз в квартал',
          6 => 'Раз в полгода',
          12 => 'Ежегодно',
          _ => 'Каждые $interval мес.',
        },
      _ => interval == 1
          ? 'Ежегодно'
          : interval % 12 == 0
              ? 'Раз в ${interval ~/ 12} г.'
              : 'Каждые $interval мес.',
    };
    return base;
  }
}
