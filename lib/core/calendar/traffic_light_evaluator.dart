import 'dart:ui' show Color;

import '../utils/dr_date.dart';
import 'workday_calculator.dart';

/// All traffic-light states from section 4.1 of the specification.
enum TrafficStatus {
  archived,
  done,
  ok,
  inProgress,
  warning,
  critical,
  overdue,
}

extension TrafficStatusX on TrafficStatus {
  String get dbValue => switch (this) {
    TrafficStatus.archived => 'archived',
    TrafficStatus.done => 'done',
    TrafficStatus.ok => 'ok',
    TrafficStatus.inProgress => 'in_progress',
    TrafficStatus.warning => 'warning',
    TrafficStatus.critical => 'critical',
    TrafficStatus.overdue => 'overdue',
  };

  String get labelRu => switch (this) {
    TrafficStatus.archived => 'В архиве',
    TrafficStatus.done => 'Исполнено',
    TrafficStatus.ok => 'В норме',
    TrafficStatus.inProgress => 'В работе',
    TrafficStatus.warning => 'Скоро истекает',
    TrafficStatus.critical => 'Критично',
    TrafficStatus.overdue => 'Просрочено',
  };

  String get shortLabelRu => switch (this) {
    TrafficStatus.archived => 'Архив',
    TrafficStatus.done => 'Готово',
    TrafficStatus.ok => 'Норма',
    TrafficStatus.inProgress => 'В работе',
    TrafficStatus.warning => 'Скоро',
    TrafficStatus.critical => 'Критично',
    TrafficStatus.overdue => 'Просрочено',
  };

  Color get color => switch (this) {
    TrafficStatus.archived => const Color(0xFF6B7280),
    TrafficStatus.done => const Color(0xFF6B7280),
    TrafficStatus.ok => const Color(0xFF2E7D4F),
    TrafficStatus.inProgress => const Color(0xFF2B6CB0),
    TrafficStatus.warning => const Color(0xFFB26A00),
    TrafficStatus.critical => const Color(0xFFC2410C),
    TrafficStatus.overdue => const Color(0xFFB42318),
  };

  String get emoji => switch (this) {
    TrafficStatus.archived => '⚫',
    TrafficStatus.done => '⚫',
    TrafficStatus.ok => '🟢',
    TrafficStatus.inProgress => '🔵',
    TrafficStatus.warning => '🟡',
    TrafficStatus.critical => '🟠',
    TrafficStatus.overdue => '🔴',
  };

  bool get isActive =>
      this != TrafficStatus.archived && this != TrafficStatus.done;
}

class TrafficResult {
  const TrafficResult({
    required this.status,
    required this.daysLeft,
    required this.criticalThreshold,
    required this.effectiveWarning,
    required this.warningThreshold,
    required this.submissionWindowTriggered,
    this.submitByDate,
    this.isWorkdaysMode = false,
    this.isInProgressOverdue = false,
    this.perpetual = false,
  });

  final TrafficStatus status;

  /// Remaining days in the unit of the deadline mode (calendar or workdays).
  final int daysLeft;
  final int criticalThreshold;
  final int effectiveWarning;
  final int warningThreshold;
  final bool submissionWindowTriggered;
  final DateTime? submitByDate;
  final bool isWorkdaysMode;

  /// `status_override == in_progress` while the deadline is already overdue.
  final bool isInProgressOverdue;
  final bool perpetual;

  bool get isActive => status.isActive;

  /// Human badge label. Overdue is never masked by "В работе".
  String get badgeText {
    if (perpetual && status == TrafficStatus.ok) return 'Бессрочный';
    if (status == TrafficStatus.overdue) {
      final a = -daysLeft;
      final unit = isWorkdaysMode
          ? pluralRu(a, 'рабочий день', 'рабочих дня', 'рабочих дней')
          : pluralRu(a, 'день', 'дня', 'дней');
      return 'Просрочено на $a $unit';
    }
    if (daysLeft >= 999999 && !perpetual) {
      return switch (status) {
        TrafficStatus.done => 'Исполнено',
        TrafficStatus.archived => 'В архиве',
        _ => 'Срок не указан',
      };
    }
    if (status == TrafficStatus.ok && daysLeft <= 0) return 'В норме';
    final unit = isWorkdaysMode ? 'раб. дн.' : 'дн.';
    return switch (status) {
      TrafficStatus.warning =>
        submissionWindowTriggered
            ? 'Пора подавать документы · $daysLeft $unit'
            : 'Осталось $daysLeft $unit',
      TrafficStatus.critical => 'Критично · осталось $daysLeft $unit',
      TrafficStatus.inProgress => 'В работе · осталось $daysLeft $unit',
      TrafficStatus.done => 'Исполнено',
      TrafficStatus.archived => 'В архиве',
      _ => 'Осталось $daysLeft $unit',
    };
  }
}

/// Pure, deterministic implementation of the strict priority algorithm from
/// section 4.1 of the DocRadar specification.
class TrafficLightEvaluator {
  const TrafficLightEvaluator({this.calendar});

  final WorkdayCalculator? calendar;

  static const defaultBuffers = [60, 30, 7, 1];

  TrafficResult evaluate({
    required DateTime today,
    DateTime? dueDate,
    bool isPerpetual = false,
    String? statusOverride,
    int leadTimeDays = 0,
    List<int> bufferDays = defaultBuffers,
    String deadlineMode = 'calendar',
    bool allActionItemsDone = false,
    int? criticalDays,
  }) {
    final sorted = [...bufferDays]..sort((a, b) => b.compareTo(a));
    final warningThreshold = sorted.isEmpty ? 30 : sorted.first;
    final workdaysMode = deadlineMode == 'workdays';
    final criticalThreshold = criticalDays ?? (workdaysMode ? 2 : 7);
    final effectiveWarning = warningThreshold > leadTimeDays
        ? warningThreshold
        : leadTimeDays;
    final submitByDate = dueDate == null || leadTimeDays <= 0
        ? null
        : addCalendarDays(dueDate, -leadTimeDays);

    int daysLeft;
    if (dueDate == null) {
      daysLeft = 999999;
    } else if (workdaysMode && calendar != null) {
      daysLeft = calendar!.workdaysBetween(today, dueDate);
    } else {
      daysLeft = calendarDaysBetween(today, dueDate);
    }

    // 1. Archived.
    if (statusOverride == 'archived') {
      return TrafficResult(
        status: TrafficStatus.archived,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered: false,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
      );
    }

    // 2. Done explicitly or all prescription items are closed.
    if (statusOverride == 'done' ||
        (allActionItemsDone && statusOverride != 'in_progress')) {
      return TrafficResult(
        status: TrafficStatus.done,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered: false,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
      );
    }

    // 3. Perpetual documents are always green.
    if (isPerpetual) {
      return TrafficResult(
        status: TrafficStatus.ok,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered: false,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
        perpetual: true,
      );
    }

    final inProgress = statusOverride == 'in_progress';

    // 4. Overdue always wins over "in progress".
    if (dueDate != null && daysLeft < 0) {
      return TrafficResult(
        status: TrafficStatus.overdue,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered: false,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
        isInProgressOverdue: inProgress,
      );
    }

    // 5. In progress, deadline not yet passed.
    if (inProgress) {
      return TrafficResult(
        status: TrafficStatus.inProgress,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered: false,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
      );
    }

    // 6. Critical threshold.
    if (dueDate != null && daysLeft <= criticalThreshold) {
      return TrafficResult(
        status: TrafficStatus.critical,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered: false,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
      );
    }

    // 7. Warning threshold, expanded by the submission window (lead time).
    if (dueDate != null && daysLeft <= effectiveWarning) {
      return TrafficResult(
        status: TrafficStatus.warning,
        daysLeft: daysLeft,
        criticalThreshold: criticalThreshold,
        effectiveWarning: effectiveWarning,
        warningThreshold: warningThreshold,
        submissionWindowTriggered:
            leadTimeDays > warningThreshold && daysLeft <= leadTimeDays,
        submitByDate: submitByDate,
        isWorkdaysMode: workdaysMode,
      );
    }

    // 8. Everything else.
    return TrafficResult(
      status: TrafficStatus.ok,
      daysLeft: daysLeft,
      criticalThreshold: criticalThreshold,
      effectiveWarning: effectiveWarning,
      warningThreshold: warningThreshold,
      submissionWindowTriggered: false,
      submitByDate: submitByDate,
      isWorkdaysMode: workdaysMode,
    );
  }
}

/// Lists every state (excluding special overrides) for dashboards and reports.
List<TrafficStatus> get dashboardTrafficOrder => const [
  TrafficStatus.overdue,
  TrafficStatus.critical,
  TrafficStatus.warning,
  TrafficStatus.inProgress,
  TrafficStatus.ok,
];
