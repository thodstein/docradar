enum PowerTriggerMode {
  dailyWeekdays('daily_weekdays', 'По будням (Пн–Пт)'),
  customDays('custom_days', 'По дням недели'),
  interval('interval', 'Каждые N часов'),
  oneShot('one_shot', 'Однократно');

  const PowerTriggerMode(this.dbValue, this.labelRu);
  final String dbValue;
  final String labelRu;

  static PowerTriggerMode fromDb(String raw) => PowerTriggerMode.values
      .firstWhere((e) => e.dbValue == raw, orElse: () => dailyWeekdays);
}

enum PowerCompletionPolicy {
  waitTasksWithCap('WAIT_TASKS_WITH_CAP', 'Ждать завершения задач (с лимитом)'),
  fixedWindow('FIXED_WINDOW', 'Строго по окончании окна'),
  manualOnly('MANUAL_ONLY', 'Только вручную при активной сессии');

  const PowerCompletionPolicy(this.dbValue, this.labelRu);
  final String dbValue;
  final String labelRu;

  static PowerCompletionPolicy fromDb(String raw) => PowerCompletionPolicy
      .values
      .firstWhere((e) => e.dbValue == raw, orElse: () => waitTasksWithCap);
}

enum TargetPowerState {
  hibernate('hibernate', 'Гибернация (S4)'),
  sleep('sleep', 'Сон (S3 / Modern Standby)'),
  shutdown('shutdown', 'Выключение (S5)');

  const TargetPowerState(this.dbValue, this.labelRu);
  final String dbValue;
  final String labelRu;

  static TargetPowerState fromDb(String raw) => TargetPowerState.values
      .firstWhere((e) => e.dbValue == raw, orElse: () => hibernate);
}

class BatteryStatus {
  const BatteryStatus({
    required this.hasBattery,
    required this.onAcPower,
    required this.percent,
  });

  final bool hasBattery;
  final bool onAcPower;
  final int percent; // 0..100, or 100 when desktop without battery

  bool get isCriticalLow => hasBattery && !onAcPower && percent < 20;
}

class PowerCapabilitiesReport {
  const PowerCapabilitiesReport({
    required this.supported,
    required this.supportsS0ModernStandby,
    required this.supportsS3Sleep,
    required this.supportsS4Hibernate,
    required this.wakeTimersEnabled,
    required this.rawOutput,
  });

  final bool supported;
  final bool supportsS0ModernStandby;
  final bool supportsS3Sleep;
  final bool supportsS4Hibernate;
  final bool wakeTimersEnabled;
  final String rawOutput;
}

class OneClickSetupResult {
  const OneClickSetupResult({
    required this.ok,
    required this.steps,
    required this.capabilities,
  });

  final bool ok;
  final List<({String name, bool ok, String message})> steps;
  final PowerCapabilitiesReport capabilities;
}

class PowerWindowState {
  const PowerWindowState({
    required this.active,
    this.scheduleId,
    this.startedAtUtc,
    this.endsAtUtc,
    this.targetState = TargetPowerState.hibernate,
    this.policy = PowerCompletionPolicy.waitTasksWithCap,
    this.maxOverrunMinutes = 30,
    this.countdownSecondsRemaining,
  });

  final bool active;
  final String? scheduleId;
  final DateTime? startedAtUtc;
  final DateTime? endsAtUtc;
  final TargetPowerState targetState;
  final PowerCompletionPolicy policy;
  final int maxOverrunMinutes;
  final int? countdownSecondsRemaining;

  PowerWindowState copyWith({
    bool? active,
    String? scheduleId,
    DateTime? startedAtUtc,
    DateTime? endsAtUtc,
    TargetPowerState? targetState,
    PowerCompletionPolicy? policy,
    int? maxOverrunMinutes,
    int? countdownSecondsRemaining,
    bool clearCountdown = false,
  }) => PowerWindowState(
    active: active ?? this.active,
    scheduleId: scheduleId ?? this.scheduleId,
    startedAtUtc: startedAtUtc ?? this.startedAtUtc,
    endsAtUtc: endsAtUtc ?? this.endsAtUtc,
    targetState: targetState ?? this.targetState,
    policy: policy ?? this.policy,
    maxOverrunMinutes: maxOverrunMinutes ?? this.maxOverrunMinutes,
    countdownSecondsRemaining: clearCountdown
        ? null
        : (countdownSecondsRemaining ?? this.countdownSecondsRemaining),
  );
}
