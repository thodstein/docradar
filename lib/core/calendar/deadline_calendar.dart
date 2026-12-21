import 'traffic_light_evaluator.dart';
import '../../data/models.dart';

/// A single cell of the monthly deadline calendar on the dashboard.
class DeadlineCalendarDay {
  const DeadlineCalendarDay({
    required this.date,
    required this.inMonth,
    required this.docs,
    this.worstStatus,
  });

  final DateTime date;
  final bool inMonth;
  final List<DocumentView> docs;
  final TrafficStatus? worstStatus;

  bool get hasDeadlines => docs.isNotEmpty;
}

/// Pure month-grid builder for the interactive "Календарь сроков" widget.
class DeadlineCalendar {
  const DeadlineCalendar._();

  /// Monday-first 6x7 grid (42 days) covering [month]'s month.
  static List<DeadlineCalendarDay> buildMonth(List<DocumentView> views, DateTime month, {bool Function(DocumentView)? include}) {
    final first = DateTime(month.year, month.month, 1);
    final gridStart = DateTime(first.year, first.month, first.day - (first.weekday - DateTime.monday));
    final byDay = <int, List<DocumentView>>{};
    for (final v in views) {
      if (v.doc.isDeleted != 0 || v.isInbox) continue;
      if (v.status == TrafficStatus.done || v.status == TrafficStatus.archived) continue;
      if (include != null && !include(v)) continue;
      final due = v.effectiveDueDate;
      if (due == null || due.year != month.year || due.month != month.month) continue;
      byDay.putIfAbsent(due.day, () => []).add(v);
    }
    for (final list in byDay.values) {
      list.sort((a, b) => a.effectiveDueDate!.compareTo(b.effectiveDueDate!));
    }
    final out = <DeadlineCalendarDay>[];
    for (var i = 0; i < 42; i++) {
      final date = DateTime(gridStart.year, gridStart.month, gridStart.day + i);
      final inMonth = date.month == month.month && date.year == month.year;
      final docs = inMonth ? (byDay[date.day] ?? const <DocumentView>[]) : const <DocumentView>[];
      out.add(DeadlineCalendarDay(
        date: date,
        inMonth: inMonth,
        docs: docs,
        worstStatus: docs.isEmpty ? null : worstStatusOf(docs),
      ));
    }
    return out;
  }

  static TrafficStatus worstStatusOf(List<DocumentView> docs) {
    if (docs.isEmpty) return TrafficStatus.ok;
    TrafficStatus worst = TrafficStatus.ok;
    var rank = -1;
    for (final v in docs) {
      final r = _rank(v.status);
      if (r > rank) {
        rank = r;
        worst = v.status;
      }
    }
    return worst;
  }

  static int _rank(TrafficStatus s) => switch (s) {
        TrafficStatus.overdue => 6,
        TrafficStatus.critical => 5,
        TrafficStatus.warning => 4,
        TrafficStatus.inProgress => 3,
        TrafficStatus.ok => 2,
        TrafficStatus.done => 1,
        TrafficStatus.archived => 0,
      };

  static DateTime monthShift(DateTime month, int delta) => DateTime(month.year, month.month + delta, 1);

  static const monthNamesRu = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];

  static String monthTitle(DateTime month) => '${monthNamesRu[month.month - 1]} ${month.year}';
}
