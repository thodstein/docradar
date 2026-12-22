import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/calendar/workday_calculator.dart';
import 'package:docradar/core/utils/dr_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final calendar = WorkdayCalculator.fromJsonString(
    // ignore: avoid_redundant_argument_values
    _calendarJson,
  );

  group('WorkdayCalculator (RU production calendar)', () {
    test('recognises 2026 New Year holidays and February 23', () {
      expect(calendar.hasYear(2026), isTrue);
      expect(calendar.isWorkday(DateTime(2026, 1, 8)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 1, 9)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 1, 12)), isTrue);
      expect(calendar.isWorkday(DateTime(2026, 2, 23)), isFalse);
      // 9 March 2026 is the transferred day off for 8 March (Sunday).
      expect(calendar.isWorkday(DateTime(2026, 3, 9)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 3, 10)), isTrue);
      expect(calendar.isWorkday(DateTime(2026, 5, 1)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 5, 11)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 6, 12)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 11, 4)), isFalse);
      expect(calendar.isWorkday(DateTime(2026, 12, 31)), isFalse);
      expect(calendar.isShortDay(DateTime(2026, 4, 30)), isTrue);
    });

    test('addWorkdays skips weekends and holidays', () {
      // Friday 6 March 2026 + 1 workday: 9 March is a holiday, so 10 March.
      expect(
        calendar.addWorkdays(DateTime(2026, 3, 6), 1),
        DateTime(2026, 3, 10),
      );
      // Thursday 30 April + 1 workday -> 4 May (1-3 May weekend; 4 May Monday).
      expect(
        calendar.addWorkdays(DateTime(2026, 4, 30), 1),
        DateTime(2026, 5, 4),
      );
      // 10 workdays after Monday 12 January 2026 -> Monday 26 January.
      expect(
        calendar.addWorkdays(DateTime(2026, 1, 12), 10),
        DateTime(2026, 1, 26),
      );
      // Zero stays put, negative walks backwards.
      expect(
        calendar.addWorkdays(DateTime(2026, 1, 12), 0),
        DateTime(2026, 1, 12),
      );
      expect(
        calendar.addWorkdays(DateTime(2026, 1, 12), -1),
        DateTime(2025, 12, 31),
      );
    });

    test('workdaysBetween counts only workdays', () {
      expect(
        calendar.workdaysBetween(DateTime(2026, 1, 8), DateTime(2026, 1, 12)),
        1,
      );
      expect(
        calendar.workdaysBetween(DateTime(2026, 1, 12), DateTime(2026, 1, 23)),
        9,
      );
      expect(
        calendar.workdaysBetween(DateTime(2026, 1, 23), DateTime(2026, 1, 12)),
        -9,
      );
      expect(
        calendar.workdaysBetween(DateTime(2026, 1, 12), DateTime(2026, 1, 12)),
        0,
      );
    });

    test('weekend warning points to the previous working day', () {
      // 7 March 2026 is Saturday; previous workday is Friday 6 March.
      final warning = calendar.weekendWarning(DateTime(2026, 3, 7));
      expect(warning, isNotNull);
      expect(warning, contains('06.03.2026'));
      expect(calendar.weekendWarning(DateTime(2026, 3, 10)), isNull);
    });

    test('deadlineFrom supports calendar and workday modes', () {
      expect(
        calendar.deadlineFrom(DateTime(2026, 4, 30), 1, 'calendar'),
        DateTime(2026, 5, 1),
      );
      expect(
        calendar.deadlineFrom(DateTime(2026, 4, 30), 1, 'workdays'),
        DateTime(2026, 5, 4),
      );
    });
  });

  group('TrafficLightEvaluator (7 states / strict priority)', () {
    const ev = TrafficLightEvaluator();

    test('archived has highest priority even when overdue', () {
      final r = ev.evaluate(
        today: DateTime(2026, 3, 1),
        dueDate: DateTime(2026, 2, 1),
        statusOverride: 'archived',
      );
      expect(r.status, TrafficStatus.archived);
    });

    test('done overrides deadline states', () {
      final r = ev.evaluate(
        today: DateTime(2026, 3, 1),
        dueDate: DateTime(2026, 2, 1),
        statusOverride: 'done',
      );
      expect(r.status, TrafficStatus.done);
    });

    test('perpetual document is always green', () {
      final r = ev.evaluate(today: DateTime(2026, 3, 1), isPerpetual: true);
      expect(r.status, TrafficStatus.ok);
      expect(r.perpetual, isTrue);
      expect(r.badgeText, 'Бессрочный');
    });

    test('overdue is never masked by in_progress override', () {
      final r = ev.evaluate(
        today: DateTime(2026, 3, 1),
        dueDate: DateTime(2026, 2, 20),
        statusOverride: 'in_progress',
      );
      expect(r.status, TrafficStatus.overdue);
      expect(r.isInProgressOverdue, isTrue);
      expect(r.daysLeft, -9);
      expect(r.badgeText, contains('Просрочено на 9'));
    });

    test('in_progress is blue while the deadline has not passed', () {
      final r = ev.evaluate(
        today: DateTime(2026, 3, 1),
        dueDate: DateTime(2026, 3, 2),
        statusOverride: 'in_progress',
      );
      expect(r.status, TrafficStatus.inProgress);
    });

    test('critical / warning / ok thresholds', () {
      final today = DateTime(2026, 3, 1);
      final critical = ev.evaluate(
        today: today,
        dueDate: today,
        bufferDays: [60, 30, 7, 1],
      );
      expect(critical.status, TrafficStatus.critical);
      expect(critical.daysLeft, 0);

      final warning = ev.evaluate(
        today: today,
        dueDate: addCalendarDays(today, 20),
        bufferDays: [60, 30, 7, 1],
      );
      expect(warning.status, TrafficStatus.warning);
      expect(warning.daysLeft, 20);

      final ok = ev.evaluate(
        today: today,
        dueDate: addCalendarDays(today, 120),
        bufferDays: [60, 30, 7, 1],
      );
      expect(ok.status, TrafficStatus.ok);
    });

    test('lead-time window expands warning and flags submission window', () {
      final today = DateTime(2026, 3, 1);
      // Due in 45 days, buffers warning at 30, but registration lead time 60 days.
      final r = ev.evaluate(
        today: today,
        dueDate: addCalendarDays(today, 45),
        leadTimeDays: 60,
        bufferDays: [30, 14, 7, 1],
      );
      expect(r.status, TrafficStatus.warning);
      expect(r.submissionWindowTriggered, isTrue);
      expect(r.effectiveWarning, 60);
      expect(r.submitByDate, addCalendarDays(addCalendarDays(today, 45), -60));
      expect(r.badgeText, contains('Пора подавать'));
    });

    test('critical still wins inside the lead-time window', () {
      final today = DateTime(2026, 3, 1);
      final r = ev.evaluate(
        today: today,
        dueDate: addCalendarDays(today, 5),
        leadTimeDays: 60,
        bufferDays: [30, 14, 7, 1],
      );
      expect(r.status, TrafficStatus.critical);
    });

    test('all action items done marks a prescription as done', () {
      final r = ev.evaluate(
        today: DateTime(2026, 3, 1),
        dueDate: DateTime(2026, 2, 1),
        allActionItemsDone: true,
      );
      expect(r.status, TrafficStatus.done);
    });

    test('workdays mode counts working days using the calendar', () {
      // Today Thursday 30 April 2026, due Tuesday 5 May 2026:
      // workdays in (30.04, 05.05] = 4 May (Mon), 5 May (Tue) -> 2 workdays.
      // Calendar days would be 5.
      final r = TrafficLightEvaluator(calendar: calendar).evaluate(
        today: DateTime(2026, 4, 30),
        dueDate: DateTime(2026, 5, 5),
        deadlineMode: 'workdays',
        bufferDays: [3, 2, 1],
        criticalDays: 0,
      );
      expect(r.isWorkdaysMode, isTrue);
      expect(r.daysLeft, 2);
      expect(r.status, TrafficStatus.warning);
    });

    test('clear mapping of all statuses to traffic colours', () {
      expect(TrafficStatus.ok.color.toARGB32(), 0xFF2E7D4F);
      expect(TrafficStatus.inProgress.color.toARGB32(), 0xFF2B6CB0);
      expect(TrafficStatus.warning.color.toARGB32(), 0xFFB26A00);
      expect(TrafficStatus.critical.color.toARGB32(), 0xFFC2410C);
      expect(TrafficStatus.overdue.color.toARGB32(), 0xFFB42318);
      expect(TrafficStatus.archived.color.toARGB32(), 0xFF6B7280);
    });
  });
}

const _calendarJson = '''
{"country":"RU","years":{"2026":{
"holidays":["2026-01-01","2026-01-02","2026-01-03","2026-01-04","2026-01-05","2026-01-06","2026-01-07","2026-01-08","2026-01-09","2026-02-23","2026-03-09","2026-05-01","2026-05-11","2026-06-12","2026-11-04","2026-12-31"],
"working_weekends":[],
"short_days":["2026-04-30","2026-05-08","2026-06-11","2026-11-03","2026-12-30"]}}}
''';
