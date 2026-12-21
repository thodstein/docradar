import '../utils/dr_date.dart';
import 'workday_calculator.dart';

/// Result of the deadline calculator (section 4 of the spec).
class DeadlineCalculation {
  const DeadlineCalculation({
    required this.deadline,
    required this.daysLeft,
    this.weekendWarning,
  });

  final DateTime deadline;

  /// Remaining days from `today` to [deadline] in the selected mode
  /// (negative when the deadline is already past).
  final int daysLeft;

  /// Warning when a fixed calendar deadline falls on a non-working day.
  final String? weekendWarning;
}

/// Offline "Калькулятор сроков": computes a deadline from a start date and
/// N calendar/workdays using the Russian production calendar, optionally
/// counting backwards (e.g. "подать не позднее" lead time).
class DeadlineCalculator {
  const DeadlineCalculator._();

  static DateTime compute({
    required DateTime start,
    required int count,
    String mode = 'calendar',
    bool backwards = false,
    WorkdayCalculator? calendar,
  }) {
    final cal = calendar ?? WorkdayCalculator.empty();
    final n = count.abs();
    final signed = backwards ? -n : n;
    if (mode == 'workdays') return cal.addWorkdays(start, signed);
    return addCalendarDays(start, signed);
  }

  static DeadlineCalculation calculate({
    required DateTime start,
    required int count,
    String mode = 'calendar',
    bool backwards = false,
    WorkdayCalculator? calendar,
    DateTime? today,
  }) {
    final cal = calendar ?? WorkdayCalculator.empty();
    final deadline = compute(start: start, count: count, mode: mode, backwards: backwards, calendar: cal);
    final day = dateOnly(today ?? DateTime.now());
    final daysLeft = mode == 'workdays' ? cal.workdaysBetween(day, deadline) : calendarDaysBetween(day, deadline);
    return DeadlineCalculation(
      deadline: deadline,
      daysLeft: daysLeft,
      weekendWarning: cal.weekendWarning(deadline),
    );
  }
}
