import 'dart:convert';
import 'dart:io';

import '../utils/dr_date.dart';

/// A plain Dart port of the Russian production calendar (`WorkdayCalculator`).
///
/// The calendar is data-driven: the bundled JSON can be replaced or augmented
/// by a user-supplied import for future years without shipping an app update.
class WorkdayCalendarData {
  WorkdayCalendarData({
    required this.country,
    required Set<DateTime> holidays,
    required Set<DateTime> workingWeekends,
    required Set<DateTime> shortDays,
  })  : holidays = Set.unmodifiable(holidays),
        workingWeekends = Set.unmodifiable(workingWeekends),
        shortDays = Set.unmodifiable(shortDays);

  final String country;
  final Set<DateTime> holidays;
  final Set<DateTime> workingWeekends;
  final Set<DateTime> shortDays;

  /// Latest calendar year covered by loaded holiday/workday data (0 if empty).
  int get maxYear {
    var m = 0;
    for (final d in holidays) {
      if (d.year > m) m = d.year;
    }
    for (final d in workingWeekends) {
      if (d.year > m) m = d.year;
    }
    return m;
  }

  factory WorkdayCalendarData.fromJson(Map<String, dynamic> json) {
    final holidays = <DateTime>{};
    final working = <DateTime>{};
    final short = <DateTime>{};
    final years = (json['years'] as Map?)?.cast<String, dynamic>() ?? const {};
    for (final entry in years.values) {
      final year = (entry as Map).cast<String, dynamic>();
      for (final raw in (year['holidays'] as List?) ?? const []) {
        final d = parseRuDate(raw.toString());
        if (d != null) holidays.add(d);
      }
      for (final raw in (year['working_weekends'] as List?) ?? const []) {
        final d = parseRuDate(raw.toString());
        if (d != null) working.add(d);
      }
      for (final raw in (year['short_days'] as List?) ?? const []) {
        final d = parseRuDate(raw.toString());
        if (d != null) short.add(d);
      }
    }
    return WorkdayCalendarData(
      country: (json['country'] ?? 'RU').toString(),
      holidays: holidays,
      workingWeekends: working,
      shortDays: short,
    );
  }

  factory WorkdayCalendarData.fromJsonString(String source) =>
      WorkdayCalendarData.fromJson(jsonDecode(source) as Map<String, dynamic>);

  factory WorkdayCalendarData.fromFile(File file) =>
      WorkdayCalendarData.fromJsonString(file.readAsStringSync());

  Set<int> get knownYears => {
        ...holidays.map((d) => d.year),
        ...workingWeekends.map((d) => d.year),
      };

  WorkdayCalendarData merge(WorkdayCalendarData other) => WorkdayCalendarData(
        country: other.country.isEmpty ? country : other.country,
        holidays: {...holidays, ...other.holidays},
        workingWeekends: {...workingWeekends, ...other.workingWeekends},
        shortDays: {...shortDays, ...other.shortDays},
      );

  Map<String, dynamic> toJson() {
    final years = <String, Map<String, List<String>>>{};
    DateTime norm(DateTime d) => dateOnly(d);
    for (final y in knownYears.toList()..sort()) {
      years['$y'] = {
        'holidays': holidays.where((d) => d.year == y).map(formatIsoDate).toList()..sort(),
        'working_weekends':
            workingWeekends.where((d) => d.year == y).map(formatIsoDate).toList()..sort(),
        'short_days': shortDays.where((d) => d.year == y).map((d) => formatIsoDate(norm(d))).toList()..sort(),
      };
    }
    return {'country': country, 'years': years};
  }
}

class WorkdayCalculator {
  WorkdayCalculator(this.data)
      : _holidays = data.holidays.map(dateOnly).toSet(),
        _workingWeekends = data.workingWeekends.map(dateOnly).toSet(),
        _shortDays = data.shortDays.map(dateOnly).toSet();

  WorkdayCalculator.fromJsonString(String source)
      : this(WorkdayCalendarData.fromJsonString(source));

  WorkdayCalculator.empty([String country = 'RU'])
      : this(WorkdayCalendarData(
          country: country,
          holidays: const {},
          workingWeekends: const {},
          shortDays: const {},
        ));

  final WorkdayCalendarData data;
  final Set<DateTime> _holidays;
  final Set<DateTime> _workingWeekends;
  final Set<DateTime> _shortDays;

  bool isHoliday(DateTime date) => _holidays.contains(dateOnly(date));

  bool isWorkingWeekend(DateTime date) => _workingWeekends.contains(dateOnly(date));

  bool isShortDay(DateTime date) => _shortDays.contains(dateOnly(date));

  bool hasYear(int year) => data.knownYears.contains(year);

  /// A workday is Mon–Fri unless it is a holiday or a transferred weekend.
  /// Transferred working Saturdays/Sundays override both weekend and holiday.
  bool isWorkday(DateTime date) {
    final d = dateOnly(date);
    if (_workingWeekends.contains(d)) return true;
    if (_holidays.contains(d)) return false;
    return d.weekday >= DateTime.monday && d.weekday <= DateTime.friday;
  }

  bool isDayOff(DateTime date) => !isWorkday(date);

  /// Adds [workdays] working days starting from the day after [start].
  /// Negative values walk backwards; zero returns the start date.
  DateTime addWorkdays(DateTime start, int workdays) {
    var cursor = dateOnly(start);
    if (workdays == 0) return cursor;
    final step = workdays > 0 ? 1 : -1;
    var left = workdays.abs();
    // Guard against pathological inputs or an all-holiday calendar.
    var guard = 0;
    while (left > 0 && guard < 36600) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day + step);
      guard++;
      if (isWorkday(cursor)) left--;
    }
    return cursor;
  }

  /// Counts working days in the half-open interval (from, to]. Returns a
  /// negative value when [to] is before [from].
  int workdaysBetween(DateTime from, DateTime to) {
    var a = dateOnly(from);
    var b = dateOnly(to);
    if (a == b) return 0;
    if (a.isAfter(b)) {
      return -workdaysBetween(b, a);
    }
    var count = 0;
    var cursor = a;
    while (cursor.isBefore(b)) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
      if (isWorkday(cursor)) count++;
    }
    return count;
  }

  /// Last working day on or before [date] — used for the "deadline falls on a
  /// weekend" hint.
  DateTime previousWorkdayOnOrBefore(DateTime date) {
    var cursor = dateOnly(date);
    var guard = 0;
    while (!isWorkday(cursor) && guard < 3660) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
      guard++;
    }
    return cursor;
  }

  DateTime nextWorkdayOnOrAfter(DateTime date) {
    var cursor = dateOnly(date);
    var guard = 0;
    while (!isWorkday(cursor) && guard < 3660) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
      guard++;
    }
    return cursor;
  }

  /// Human-readable warning when a fixed calendar deadline falls on a day off.
  String? weekendWarning(DateTime? dueDate) {
    if (dueDate == null) return null;
    if (isWorkday(dueDate)) return null;
    final prev = previousWorkdayOnOrBefore(dueDate);
    final wd = shortWeekdaysRu[prev.weekday - 1];
    return 'Срок выпадает на выходной; последний рабочий день — $wd ${formatDate(prev)}';
  }

  /// Computes a deadline from a receipt date and an N-day response window.
  DateTime deadlineFrom(DateTime start, int count, String mode) =>
      mode == 'workdays' ? addWorkdays(start, count) : addCalendarDays(start, count);
}
