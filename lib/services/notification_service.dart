import 'dart:convert';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../core/calendar/traffic_light_evaluator.dart';
import '../core/calendar/workday_calculator.dart';
import '../core/utils/dr_date.dart';
import '../core/utils/safe_log.dart';
import '../data/models.dart';

class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.payload,
    this.repeatDaily = false,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String payload;
  final bool repeatDaily;
}

class NotificationPlan {
  const NotificationPlan({
    required this.items,
    required this.overdue,
    required this.critical,
    required this.warning,
    this.overdueCustody = 0,
    this.unansweredLetters = 0,
    this.nearest = const [],
  });

  final List<PlannedNotification> items;
  final int overdue;
  final int critical;
  final int warning;
  final int overdueCustody;
  final int unansweredLetters;

  /// Three nearest deadlines as non-sensitive lines (`ДД.ММ.ГГГГ · через N дн.`)
  /// safe to publish to the Android home widget (no document titles).
  final List<String> nearest;

  String? get urgentSummary {
    if (overdue + critical + warning + overdueCustody == 0) return null;
    final parts = <String>[
      if (overdue > 0) 'просрочено: $overdue',
      if (critical > 0) 'срочно: $critical',
      if (warning > 0) 'скоро срок: $warning',
      if (overdueCustody > 0) 'не возвращены оригиналы: $overdueCustody',
    ];
    return parts.join(' · ');
  }
}

/// Local notifications for deadlines, daily digest and the Android home widget.
/// Everything is scheduled locally — no push services or network involved.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const int digestId = 9000;
  static const int urgentId = 9001;
  static const String _guid = '2f8f6f0e-4d1b-4f0e-9a7a-0d5d7c0f1a11';
  static const String digestPayload = 'docradar://dashboard';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _initTried = false;
  void Function(String? payload)? _onTap;
  void Function(String actionId, String? payload)? _onAction;

  bool get isInitialized => _initialized;

  Future<void> init({
    void Function(String? payload)? onTap,
    void Function(String actionId, String? payload)? onAction,
    Directory? stateDir,
  }) async {
    _onTap = onTap ?? _onTap;
    _onAction = onAction ?? _onAction;
    _stateDir = stateDir ?? _stateDir;
    if (_initTried) return;
    _initTried = true;
    // Native notification plugins are not registered inside `flutter test`.
    if (Platform.environment['FLUTTER_TEST'] == 'true') return;
    try {
      tzdata.initializeTimeZones();
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const windows = WindowsInitializationSettings(
        appName: 'DocRadar',
        appUserModelId: 'ru.docradar.docradar',
        guid: _guid,
      );
      const settings = InitializationSettings(
        android: android,
        windows: windows,
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          final action = response.actionId;
          if (action != null &&
              action.isNotEmpty &&
              action != 'open' &&
              _onAction != null) {
            _onAction!(action, response.payload);
          } else {
            _onTap?.call(response.payload);
          }
        },
      );
      _initialized = true;
    } catch (e) {
      SafeLog.warn(
        'Notification init failed: ${e.runtimeType}',
        name: 'notify',
      );
    }
  }

  Directory? _stateDir;
  void attachStateDir(Directory dir) => _stateDir = dir;

  Future<void> requestPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } catch (e) {
      SafeLog.warn(
        'Notification permission request failed: ${e.runtimeType}',
        name: 'notify',
      );
    }
  }

  /// Notification details. With [withActions] Android adds the inline
  /// `Открыть` / `Отложить` / `В работу` buttons (section 7 of the spec).
  NotificationDetails _details({bool withActions = false}) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          'docradar_deadlines',
          'Сроки документов',
          channelDescription:
              'Напоминания о сроках, сводка и срочные уведомления DocRadar',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          actions: withActions
              ? const [
                  AndroidNotificationAction(
                    'open',
                    'Открыть',
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                  AndroidNotificationAction(
                    'snooze',
                    'Отложить',
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                  AndroidNotificationAction(
                    'in_work',
                    'В работу',
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                ]
              : null,
        ),
        windows: const WindowsNotificationDetails(),
      );

  /// Whether [at] falls inside the configured quiet hours. Handles windows
  /// that cross midnight (e.g. 23:00–08:00).
  static bool isQuiet(
    DateTime at, {
    bool enabled = false,
    int startHour = 23,
    int endHour = 8,
  }) {
    if (!enabled || startHour == endHour) return false;
    final h = at.hour;
    if (startHour < endHour) return h >= startHour && h < endHour;
    return h >= startHour || h < endHour;
  }

  /// Moves a notification that falls into quiet hours to the end of the quiet
  /// window (leaves other times untouched).
  static DateTime adjustForQuiet(
    DateTime at, {
    bool enabled = false,
    int startHour = 23,
    int endHour = 8,
  }) {
    if (!isQuiet(at, enabled: enabled, startHour: startHour, endHour: endHour))
      return at;
    final candidate = DateTime(at.year, at.month, at.day, endHour, 0);
    if (candidate.isAfter(at)) return candidate;
    return candidate.add(const Duration(days: 1));
  }

  /// Pure planning function — deterministic and unit-testable.
  static NotificationPlan buildPlan(
    List<DocumentView> views, {
    required DateTime now,
    int reminderDaysBefore = 3,
    bool digestEnabled = true,
    int digestHour = 9,
    int digestMinute = 0,
    WorkdayCalculator? calendar,
    bool leadTimeAlerts = true,
    bool custodyAlerts = true,
    bool quietHoursEnabled = false,
    int quietStartHour = 23,
    int quietEndHour = 8,
    bool hideNotificationTitles = false,
    Map<String, int> snoozedUntil = const {},
  }) {
    DateTime quiet(DateTime at) => adjustForQuiet(
      at,
      enabled: quietHoursEnabled,
      startHour: quietStartHour,
      endHour: quietEndHour,
    );
    final cal = calendar ?? WorkdayCalculator.empty();
    final today = dateOnly(now);
    final nowMs = now.millisecondsSinceEpoch;
    final snoozedIds = snoozedUntil.entries
        .where((e) => e.value > nowMs)
        .map((e) => e.key)
        .toSet();
    final active = views
        .where(
          (v) =>
              v.doc.isDeleted == 0 &&
              v.doc.isInbox != 1 &&
              !snoozedIds.contains(v.id),
        )
        .toList();
    int count(TrafficStatus s) => active.where((v) => v.status == s).length;
    final overdue = count(TrafficStatus.overdue);
    final critical = count(TrafficStatus.critical);
    final warning = count(TrafficStatus.warning);
    final items = <PlannedNotification>[];
    final overdueCustody = active
        .where((v) => v.isCustodyReturnOverdue(today))
        .length;
    final unansweredLetters = active
        .where(
          (v) =>
              v.doc.docType == 'correspondence' &&
              v.status.isActive &&
              v.status != TrafficStatus.overdue,
        )
        .length;

    DateTime nextDaily(int hour, int minute, {int? addDays}) {
      var candidate = DateTime(
        now.year,
        now.month,
        now.day + (addDays ?? 0),
        hour,
        minute,
      );
      if (addDays == null && !candidate.isAfter(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }
      return candidate;
    }

    if (digestEnabled) {
      final parts = <String>[
        if (overdue > 0) 'Просрочено: $overdue',
        if (critical > 0) 'Срочно: $critical',
        if (warning > 0) 'Скоро срок: $warning',
        if (overdueCustody > 0) 'Не возвращены оригиналы: $overdueCustody',
        'Всего активных: ${active.where((v) => v.status.isActive).length}',
      ];
      // Morning digest only on working days (Russian production calendar).
      // One-shot occurrences are pre-scheduled for the next 3 weeks; the plan
      // is rebuilt on every unlock / app start (and Android reschedules after
      // reboot), so holidays and transferred weekends are always respected.
      var cursor = now;
      var scheduledWorkdays = 0;
      var offset = 0;
      while (scheduledWorkdays < 21 && offset < 60) {
        final candidate = DateTime(
          cursor.year,
          cursor.month,
          cursor.day + offset,
          digestHour,
          digestMinute,
        );
        offset++;
        if (!candidate.isAfter(now)) continue;
        if (!cal.isWorkday(candidate)) continue;
        items.add(
          PlannedNotification(
            id: digestId + scheduledWorkdays,
            at: quiet(candidate),
            title: 'DocRadar · сводка по срокам',
            body: parts.join(' · '),
            payload: digestPayload,
          ),
        );
        scheduledWorkdays++;
      }
      cursor = now;
    }

    final reminder = reminderDaysBefore.clamp(0, 90);
    var nextId = 10000;
    int stableId(String docId, int floor) {
      var h = 0;
      for (final unit in docId.codeUnits) {
        h = (h * 31 + unit) & 0x7fffffff;
      }
      final id = floor + (h % 7000);
      while (items.any((i) => i.id == id)) {
        nextId++;
        return nextId;
      }
      return id;
    }

    String displayTitle(DocumentView v) =>
        hideNotificationTitles ? 'Документ без названия' : v.title;

    String what(DocumentView v) {
      final due = v.effectiveDueDate;
      if (hideNotificationTitles) {
        return due == null
            ? v.docTypeRu
            : '${v.docTypeRu} · срок ${formatDate(due)}';
      }
      if (due == null) return v.title;
      return '${v.title} · срок ${formatDate(due)}';
    }

    final deadlineSorted = [...active]
      ..sort((a, b) {
        final ad = a.effectiveDueDate;
        final bd = b.effectiveDueDate;
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });

    for (final v in deadlineSorted) {
      if (items.length >= 48) break;
      final due = v.effectiveDueDate;
      if (due == null) continue;
      if (v.status == TrafficStatus.archived || v.status == TrafficStatus.done)
        continue;

      // 1) Due-day notification at 09:00 local time.
      final dueMorning = nextDaily(
        digestHour,
        digestMinute,
        addDays: calendarDaysBetween(now, due),
      );
      if (dueMorning.isAfter(now)) {
        items.add(
          PlannedNotification(
            id: stableId(v.id, 18000),
            at: quiet(dueMorning),
            title: v.status == TrafficStatus.overdue
                ? 'Срок истёк: ${displayTitle(v)}'
                : 'Срок сегодня: ${displayTitle(v)}',
            body: v.status == TrafficStatus.overdue
                ? daysLeftRu(v.traffic.daysLeft)
                : hideNotificationTitles
                ? v.docTypeRu
                : '${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''}',
            payload: 'docradar://doc/${v.id}',
          ),
        );
      }

      // 2) Advance reminder N days before the deadline (not for overdue docs).
      if (reminder > 0 && v.status != TrafficStatus.overdue) {
        final remindDay = addCalendarDays(due, -reminder);
        final remindAt = nextDaily(
          digestHour,
          digestMinute,
          addDays: calendarDaysBetween(now, remindDay),
        );
        if (remindAt.isAfter(now) && remindAt.isBefore(dueMorning)) {
          items.add(
            PlannedNotification(
              id: stableId(v.id, 10000),
              at: quiet(remindAt),
              title: 'Напоминание о сроке: ${displayTitle(v)}',
              body:
                  'Осталось $reminder ${pluralRu(reminder, 'день', 'дня', 'дней')} · ${what(v)}',
              payload: 'docradar://doc/${v.id}',
            ),
          );
        }
      }

      // 3) Lead-time reminder: "Подать не позднее <submitByDate>".
      if (leadTimeAlerts &&
          v.doc.leadTimeDays > 0 &&
          v.traffic.submitByDate != null &&
          v.status != TrafficStatus.overdue) {
        final submitBy = v.traffic.submitByDate!;
        final submitAt = nextDaily(
          digestHour,
          digestMinute,
          addDays: calendarDaysBetween(now, submitBy),
        );
        if (submitAt.isAfter(now) && submitAt.isBefore(dueMorning)) {
          items.add(
            PlannedNotification(
              id: stableId(v.id, 25000),
              at: quiet(submitAt),
              title: 'Пора подать документ: ${displayTitle(v)}',
              body:
                  'Подать не позднее ${formatDate(submitBy)} (запас ${v.doc.leadTimeDays} ${pluralRu(v.doc.leadTimeDays, 'день', 'дня', 'дней')})',
              payload: 'docradar://doc/${v.id}',
            ),
          );
        }
      }

      // 4) Custody return reminder for handed-out paper originals.
      if (custodyAlerts &&
          v.isHandedOut &&
          v.custodyReturnDate != null &&
          v.status != TrafficStatus.archived) {
        final ret = v.custodyReturnDate!;
        final retDay = calendarDaysBetween(now, ret) < 0 ? today : ret;
        final retAt = nextDaily(
          digestHour,
          digestMinute,
          addDays: calendarDaysBetween(now, retDay),
        );
        if (retAt.isAfter(now)) {
          final holder = (v.doc.custodyHolder ?? '').trim();
          items.add(
            PlannedNotification(
              id: stableId(v.id, 32000),
              at: quiet(retAt),
              title: v.isCustodyReturnOverdue(today)
                  ? 'Просрочен возврат оригинала: ${displayTitle(v)}'
                  : 'Верните оригинал: ${displayTitle(v)}',
              body:
                  '${holder.isEmpty ? 'Оригинал выдан' : 'У: $holder'} · вернуть ${formatDate(ret)}',
              payload: 'docradar://doc/${v.id}',
            ),
          );
        }
      }
    }
    if (items.length > 80) items.removeRange(80, items.length);
    final nearest = deadlineSorted
        .where(
          (v) =>
              v.effectiveDueDate != null &&
              v.status != TrafficStatus.done &&
              v.status != TrafficStatus.archived,
        )
        .take(3)
        .map((v) {
          final dl = v.traffic.daysLeft;
          final tail = dl < 0
              ? 'просрочено на ${-dl} дн.'
              : (dl == 0 ? 'сегодня' : 'через $dl дн.');
          return '${formatDate(v.effectiveDueDate!)} · $tail';
        })
        .toList();
    return NotificationPlan(
      items: items,
      overdue: overdue,
      critical: critical,
      warning: warning,
      overdueCustody: overdueCustody,
      unansweredLetters: unansweredLetters,
      nearest: nearest,
    );
  }

  /// Cancels obsolete scheduled notifications and applies [plan].
  Future<int> applyPlan(NotificationPlan plan) async {
    if (!_initialized) return 0;
    try {
      // Preserve postponed reminders (ids 100000..899999) while rescheduling
      // the regular plan.
      List<PendingNotificationRequest> pending = const [];
      try {
        pending = await _plugin.pendingNotificationRequests();
      } catch (_) {
        await _plugin.cancelAll();
      }
      for (final request in pending) {
        if (request.id >= 100000 && request.id < 900000) continue;
        await _plugin.cancel(id: request.id);
      }
      var scheduled = 0;
      for (final p in plan.items) {
        try {
          await _plugin.zonedSchedule(
            id: p.id,
            title: p.title,
            body: p.body,
            scheduledDate: tz.TZDateTime.from(p.at.toUtc(), tz.UTC),
            notificationDetails: _details(
              withActions: p.payload.startsWith('docradar://doc/'),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: p.payload,
            matchDateTimeComponents: p.repeatDaily
                ? DateTimeComponents.time
                : null,
          );
          scheduled++;
        } catch (e) {
          SafeLog.warn(
            'Scheduling failed for ${p.id}: ${e.runtimeType}',
            name: 'notify',
          );
        }
      }
      return scheduled;
    } catch (e) {
      SafeLog.warn('applyPlan failed: ${e.runtimeType}', name: 'notify');
      return 0;
    }
  }

  /// Shows an urgent summary notification once per state/day change.
  Future<void> maybeShowUrgent(NotificationPlan plan) async {
    if (!_initialized) return;
    final summary = plan.urgentSummary;
    if (summary == null) return;
    final today = formatIsoDate(DateTime.now());
    final key = '$today|$summary';
    try {
      final dir = _stateDir;
      if (dir != null) {
        final file = File(
          '${dir.path}${Platform.pathSeparator}last_urgent.txt',
        );
        if (file.existsSync() && file.readAsStringSync().trim() == key) return;
        if (!dir.existsSync()) dir.createSync(recursive: true);
        file.writeAsStringSync(key);
      }
      await _plugin.show(
        id: urgentId,
        title: 'DocRadar: документы требуют внимания',
        body: summary,
        notificationDetails: _details(),
        payload: 'docradar://registry?filter=urgent',
      );
    } catch (e) {
      SafeLog.warn(
        'Urgent notification failed: ${e.runtimeType}',
        name: 'notify',
      );
    }
  }

  Future<void> showTest() async {
    if (!_initialized) await init();
    if (!_initialized) return;
    try {
      await _plugin.show(
        id: 9002,
        title: 'DocRadar',
        body: 'Уведомления работают. Напоминания о сроках будут приходить на этом устройстве.',
        notificationDetails: _details(),
        payload: 'docradar://dashboard',
      );
    } catch (_) {}
  }

  static int snoozeNotificationId(String payload) {
    var h = 0;
    for (final unit in payload.codeUnits) {
      h = (h * 31 + unit) & 0x7fffffff;
    }
    return 100000 + (h % 800000);
  }

  /// Reschedules the notification for [payload] one hour from now (the
  /// `Отложить` inline action).
  Future<void> snooze(
    String? payload, {
    Duration delay = const Duration(hours: 1),
  }) async {
    if (!_initialized || payload == null || payload.isEmpty) return;
    try {
      final at = tz.TZDateTime.now(tz.UTC).add(delay);
      await _plugin.zonedSchedule(
        id: snoozeNotificationId(payload),
        title: 'DocRadar · напоминание отложено',
        body: 'Вернитесь к документу и проверьте срок.',
        scheduledDate: at,
        notificationDetails: _details(
          withActions: payload.startsWith('docradar://doc/'),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
      );
    } catch (e) {
      SafeLog.warn('Snooze failed: ${e.runtimeType}', name: 'notify');
    }
  }

  Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  /// Publishes counters to the Android home widget (when configured).
  Future<void> updateHomeWidget(NotificationPlan plan) async {
    if (!Platform.isAndroid) return;
    try {
      await HomeWidget.saveWidgetData<int>('overdue', plan.overdue);
      await HomeWidget.saveWidgetData<int>('critical', plan.critical);
      await HomeWidget.saveWidgetData<int>('warning', plan.warning);
      await HomeWidget.saveWidgetData<int>(
        'updated',
        DateTime.now().millisecondsSinceEpoch,
      );
      await HomeWidget.saveWidgetData<String>(
        'summary',
        _homeWidgetSummary(plan),
      );
      await HomeWidget.saveWidgetData<String>(
        'nearest',
        plan.nearest.join('\n'),
      );
      await HomeWidget.updateWidget(androidName: 'DocRadarWidgetProvider');
    } catch (e) {
      SafeLog.warn(
        'Home widget update failed: ${e.runtimeType}',
        name: 'notify',
      );
    }
  }

  static String _homeWidgetSummary(NotificationPlan plan) {
    final parts = <String>[
      if (plan.overdue > 0) 'Просрочено: ${plan.overdue}',
      if (plan.critical > 0) 'Срочно: ${plan.critical}',
      if (plan.warning > 0) 'Скоро: ${plan.warning}',
    ];
    return parts.isEmpty ? 'Всё под контролем' : parts.join(' · ');
  }

  /// Registers the Android WorkManager periodic refresh (posts a generic
  /// "open the app" reminder once a day; no vault data is read in background).
  Future<void> registerBackgroundRefresh() async {
    if (!Platform.isAndroid) return;
    try {
      await Workmanager().initialize(notificationCallbackDispatcher);
      await Workmanager().registerPeriodicTask(
        'docradar-reminder',
        'docradarReminder',
        frequency: const Duration(hours: 24),
        initialDelay: const Duration(hours: 12),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.notRequired),
      );
    } catch (e) {
      SafeLog.warn(
        'WorkManager registration failed: ${e.runtimeType}',
        name: 'notify',
      );
    }
  }
}

@pragma('vm:entry-point')
void notificationCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      tzdata.initializeTimeZones();
      final plugin = FlutterLocalNotificationsPlugin();
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await plugin.initialize(
        settings: const InitializationSettings(android: android),
      );
      await plugin.show(
        id: 9003,
        title: 'DocRadar',
        body: 'Откройте приложение, чтобы проверить сроки документов.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'docradar_deadlines',
            'Сроки документов',
            channelDescription: 'Напоминания о сроках и сводка DocRadar',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
        payload: NotificationService.digestPayload,
      );
    } catch (_) {}
    return Future.value(true);
  });
}

/// Small helper to encode a notification payload for tests/logging.
String encodeNotificationPayload(Map<String, Object?> payload) =>
    jsonEncode(payload);
