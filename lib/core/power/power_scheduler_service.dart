import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import 'power_models.dart';
import 'power_platform_bridge.dart';

enum PowerTickAction {
  none,
  countdownWarning,
  enterPowerState,
  batteryEmergencyHibernate,
}

class PowerTickDecision {
  const PowerTickDecision({
    required this.action,
    this.targetState,
    this.countdownSeconds,
    this.reason = '',
  });

  final PowerTickAction action;
  final TargetPowerState? targetState;
  final int? countdownSeconds;
  final String reason;
}

/// Autonomous PC power scheduling & guard engine (TZ v2.0 §2):
/// - `power_schedules` & `power_events_log` CRUD
/// - `active_duration_minutes` window state machine
/// - `UserActivityGuard` (60 s warning countdown when user/session active)
/// - `BatteryGuard` (< 20 % off AC -> immediate S4 hibernate)
/// - `WAIT_TASKS_WITH_CAP` (default 30 min max overrun)
class PowerSchedulerService {
  PowerSchedulerService({
    required this.db,
    PowerPlatformBridge? bridge,
    Uuid? uuid,
  }) : bridge = bridge ?? PowerPlatformBridge(),
       _uuid = uuid ?? const Uuid();

  final AppDatabase db;
  final PowerPlatformBridge bridge;
  final Uuid _uuid;

  PowerWindowState _window = const PowerWindowState(active: false);
  DateTime? _countdownStartedAtUtc;

  PowerWindowState get window => _window;

  Future<List<PowerScheduleRow>> listSchedules() =>
      (db.select(db.powerSchedules)
            ..orderBy([(t) => d.OrderingTerm.desc(t.createdAtUtc)]))
          .get();

  Future<PowerScheduleRow> saveSchedule({
    String? id,
    required PowerTriggerMode triggerMode,
    required String cronOrTimeExpression,
    int activeDurationMinutes = 60,
    PowerCompletionPolicy completionPolicy =
        PowerCompletionPolicy.waitTasksWithCap,
    TargetPowerState targetPowerState = TargetPowerState.hibernate,
    bool startWebTunnel = true,
    bool startTgBridge = true,
    bool isEnabled = true,
  }) async {
    final rowId = (id == null || id.isEmpty) ? _uuid.v4() : id;
    final clampedDuration = activeDurationMinutes.clamp(5, 960);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final companion = PowerSchedulesCompanion.insert(
      id: rowId,
      triggerMode: triggerMode.dbValue,
      cronOrTimeExpression: cronOrTimeExpression.trim(),
      activeDurationMinutes: d.Value(clampedDuration),
      completionPolicy: d.Value(completionPolicy.dbValue),
      targetPowerState: d.Value(targetPowerState.dbValue),
      startWebTunnel: d.Value(startWebTunnel ? 1 : 0),
      startTgBridge: d.Value(startTgBridge ? 1 : 0),
      isEnabled: d.Value(isEnabled ? 1 : 0),
      createdAtUtc: nowMs,
    );
    await db.into(db.powerSchedules).insertOnConflictUpdate(companion);
    return (db.select(db.powerSchedules)..where((t) => t.id.equals(rowId)))
        .getSingle();
  }

  Future<void> deleteSchedule(String id) async {
    await (db.delete(db.powerSchedules)..where((t) => t.id.equals(id))).go();
  }

  Future<void> logEvent({
    String? scheduleId,
    required String eventType,
    Map<String, dynamic>? details,
    DateTime? atUtc,
  }) async {
    final ms = (atUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch;
    await db.into(db.powerEventsLogs).insert(
      PowerEventsLogsCompanion.insert(
        id: _uuid.v4(),
        scheduleId: d.Value(scheduleId),
        eventType: eventType,
        detailsJson: d.Value(details == null ? null : jsonEncode(details)),
        timestampUtc: ms,
      ),
    );
  }

  Future<List<PowerEventRow>> recentEvents({int limit = 50}) =>
      (db.select(db.powerEventsLogs)
            ..orderBy([(t) => d.OrderingTerm.desc(t.timestampUtc)])
            ..limit(limit))
          .get();

  /// Computes the next wake time in UTC for a schedule row.
  ///
  /// Accepted `cronOrTimeExpression` formats:
  /// - `daily_weekdays`: `"HH:MM"` (local time)
  /// - `custom_days`: `"1,3,5@08:55"` (ISO weekday 1=Mon..7=Sun)
  /// - `interval`: `"4"` (hours)
  /// - `one_shot`: ISO-8601 timestamp
  static DateTime? computeNextWakeUtc(
    PowerScheduleRow schedule,
    DateTime nowUtc,
  ) {
    final mode = PowerTriggerMode.fromDb(schedule.triggerMode);
    final expr = schedule.cronOrTimeExpression.trim();
    if (schedule.isEnabled == 0 || expr.isEmpty) return null;

    ({int h, int m})? parseTime(String s) {
      final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
      if (match == null) return null;
      final h = int.parse(match.group(1)!).clamp(0, 23);
      final m = int.parse(match.group(2)!).clamp(0, 59);
      return (h: h, m: m);
    }

    switch (mode) {
      case PowerTriggerMode.interval:
        final hours = int.tryParse(expr);
        if (hours == null || hours <= 0) return null;
        return nowUtc.add(Duration(hours: hours));
      case PowerTriggerMode.oneShot:
        final parsed = DateTime.tryParse(expr)?.toUtc();
        if (parsed == null || !parsed.isAfter(nowUtc)) return null;
        return parsed;
      case PowerTriggerMode.dailyWeekdays:
        final hm = parseTime(expr);
        if (hm == null) return null;
        final base = nowUtc.toLocal();
        for (var i = 0; i <= 7; i++) {
          final day = DateTime(base.year, base.month, base.day + i, hm.h, hm.m);
          if (day.weekday <= DateTime.friday && day.toUtc().isAfter(nowUtc)) {
            return day.toUtc();
          }
        }
        return null;
      case PowerTriggerMode.customDays:
        final parts = expr.split('@');
        if (parts.length != 2) return null;
        final days = parts[0]
            .split(',')
            .map((s) => int.tryParse(s.trim()))
            .whereType<int>()
            .where((d) => d >= 1 && d <= 7)
            .toSet();
        final hm = parseTime(parts[1]);
        if (days.isEmpty || hm == null) return null;
        final base = nowUtc.toLocal();
        for (var i = 0; i <= 7; i++) {
          final day = DateTime(base.year, base.month, base.day + i, hm.h, hm.m);
          if (days.contains(day.weekday) && day.toUtc().isAfter(nowUtc)) {
            return day.toUtc();
          }
        }
        return null;
    }
  }

  /// Whether [schedule] should fire between [lastCheckUtc] and [nowUtc].
  ///
  /// Time-of-day modes fire when their next occurrence after [lastCheckUtc]
  /// has passed. `interval` fires once [lastStartUtc] + N hours has elapsed
  /// (callers seed [lastStartUtc] with the unlock time so it never fires
  /// immediately).
  static bool isDue(
    PowerScheduleRow schedule, {
    required DateTime lastCheckUtc,
    required DateTime nowUtc,
    DateTime? lastStartUtc,
  }) {
    if (schedule.isEnabled == 0) return false;
    if (PowerTriggerMode.fromDb(schedule.triggerMode) ==
        PowerTriggerMode.interval) {
      final hours = int.tryParse(schedule.cronOrTimeExpression.trim());
      if (hours == null || hours <= 0 || lastStartUtc == null) return false;
      return !nowUtc.isBefore(lastStartUtc.add(Duration(hours: hours)));
    }
    final next = computeNextWakeUtc(schedule, lastCheckUtc);
    return next != null && !next.isAfter(nowUtc);
  }

  Future<void> startWindow(
    PowerScheduleRow schedule, {
    DateTime? nowUtc,
  }) async {
    final now = nowUtc ?? DateTime.now().toUtc();
    _countdownStartedAtUtc = null;
    _window = PowerWindowState(
      active: true,
      scheduleId: schedule.id,
      startedAtUtc: now,
      endsAtUtc: now.add(Duration(minutes: schedule.activeDurationMinutes)),
      targetState: TargetPowerState.fromDb(schedule.targetPowerState),
      policy: PowerCompletionPolicy.fromDb(schedule.completionPolicy),
    );
    await bridge.setKeepAwake(true);
    await logEvent(
      scheduleId: schedule.id,
      eventType: 'WAKE_TRIGGERED',
      details: {
        'duration_min': schedule.activeDurationMinutes,
        'target': schedule.targetPowerState,
      },
      atUtc: now,
    );
  }

  Future<void> extendWindow({int minutes = 30}) async {
    if (!_window.active || _window.endsAtUtc == null) return;
    _countdownStartedAtUtc = null;
    _window = _window.copyWith(
      endsAtUtc: _window.endsAtUtc!.add(Duration(minutes: minutes)),
      clearCountdown: true,
    );
    await logEvent(
      scheduleId: _window.scheduleId,
      eventType: 'EXTENDED',
      details: {'added_min': minutes},
    );
  }

  Future<void> cancelPendingSleep() async {
    _countdownStartedAtUtc = null;
    _window = const PowerWindowState(active: false);
    await bridge.setKeepAwake(false);
    await logEvent(eventType: 'ABORT_BY_USER');
  }

  /// Evaluates BatteryGuard, active window expiry, WAIT_TASKS_WITH_CAP, and
  /// UserActivityGuard (60 s warning countdown before entering sleep/hibernate).
  Future<PowerTickDecision> evaluateTick({
    DateTime? nowUtc,
    bool hasBackgroundTasks = false,
    bool hasActiveRemoteSessions = false,
    BatteryStatus? batteryOverride,
    Duration? idleOverride,
  }) async {
    final now = nowUtc ?? DateTime.now().toUtc();

    // 1. BatteryGuard overrides everything when battery drops below 20% off AC.
    final battery = batteryOverride ?? await bridge.getBatteryStatus();
    if (battery.isCriticalLow) {
      await logEvent(
        scheduleId: _window.scheduleId,
        eventType: 'BATTERY_LOW',
        details: {'percent': battery.percent},
        atUtc: now,
      );
      _window = const PowerWindowState(active: false);
      _countdownStartedAtUtc = null;
      await bridge.setKeepAwake(false);
      return const PowerTickDecision(
        action: PowerTickAction.batteryEmergencyHibernate,
        targetState: TargetPowerState.hibernate,
        reason: 'Заряд АКБ ниже 20% без сети — экстренная гибернация S4.',
      );
    }

    if (!_window.active || _window.endsAtUtc == null) {
      return const PowerTickDecision(action: PowerTickAction.none);
    }

    // Window still open.
    if (now.isBefore(_window.endsAtUtc!)) {
      return const PowerTickDecision(action: PowerTickAction.none);
    }

    // Window expired: check completion policy.
    final overrunEnd = _window.endsAtUtc!.add(
      Duration(minutes: _window.maxOverrunMinutes),
    );
    if (_window.policy == PowerCompletionPolicy.manualOnly) {
      return const PowerTickDecision(
        action: PowerTickAction.none,
        reason: 'Политика MANUAL_ONLY: автосон отключён.',
      );
    }
    if (_window.policy == PowerCompletionPolicy.waitTasksWithCap &&
        hasBackgroundTasks &&
        now.isBefore(overrunEnd)) {
      return const PowerTickDecision(
        action: PowerTickAction.none,
        reason: 'Ожидание завершения фоновых задач (WAIT_TASKS_WITH_CAP).',
      );
    }

    // UserActivityGuard: warn for 60 s if user interacted recently (< 3 min)
    // or a remote web/tunnel session is active.
    final idle = idleOverride ?? await bridge.getIdleDuration();
    final userActive = idle < const Duration(minutes: 3) || hasActiveRemoteSessions;
    if (userActive) {
      _countdownStartedAtUtc ??= now;
      final elapsed = now.difference(_countdownStartedAtUtc!).inSeconds;
      final left = (60 - elapsed).clamp(0, 60);
      if (left > 0) {
        _window = _window.copyWith(countdownSecondsRemaining: left);
        return PowerTickDecision(
          action: PowerTickAction.countdownWarning,
          targetState: _window.targetState,
          countdownSeconds: left,
          reason: 'Обнаружена активность пользователя/сессии.',
        );
      }
    }

    final target = _window.targetState;
    final schedId = _window.scheduleId;
    _window = const PowerWindowState(active: false);
    _countdownStartedAtUtc = null;
    await bridge.setKeepAwake(false);
    await logEvent(
      scheduleId: schedId,
      eventType: 'SLEEP_EXECUTED',
      details: {'target': target.dbValue},
      atUtc: now,
    );
    return PowerTickDecision(
      action: PowerTickAction.enterPowerState,
      targetState: target,
      reason: 'Окно активности завершено.',
    );
  }
}
