import 'dart:convert';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../core/calendar/traffic_light_evaluator.dart';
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
  });

  final List<PlannedNotification> items;
  final int overdue;
  final int critical;
  final int warning;

  String? get urgentSummary {
    if (overdue + critical + warning == 0) return null;
    final parts = <String>[
      if (overdue > 0) 'просрочено: $overdue',
      if (critical > 0) 'срочно: $critical',
      if (warning > 0) 'скоро срок: $warning',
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

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _initTried = false;
  void Function(String? payload)? _onTap;

  bool get isInitialized => _initialized;

  Future<void> init({void Function(String? payload)? onTap, Directory? stateDir}) async {
    _onTap = onTap ?? _onTap;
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
      const settings = InitializationSettings(android: android, windows: windows);
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) => _onTap?.call(response.payload),
      );
      _initialized = true;
    } catch (e) {
      SafeLog.warn('Notification init failed: ${e.runtimeType}', name: 'notify');
    }
  }

  Directory? _stateDir;
  void attachStateDir(Directory dir) => _stateDir = dir;

  Future<void> requestPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } catch (e) {
      SafeLog.warn('Notification permission request failed: ${e.runtimeType}', name: 'notify');
    }
  }

  NotificationDetails _details() => const NotificationDetails(
        android: AndroidNotificationDetails(
          'docradar_deadlines',
          'Сроки документов',
          channelDescription: 'Напоминания о сроках, сводка и срочные уведомления DocRadar',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
        ),
        windows: WindowsNotificationDetails(),
      );

  /// Pure planning function — deterministic and unit-testable.
  static NotificationPlan buildPlan(
    List<DocumentView> views, {
    required DateTime now,
    int reminderDaysBefore = 3,
    bool digestEnabled = true,
    int digestHour = 9,
    int digestMinute = 0,
  }) {
    final active = views.where((v) => v.doc.isDeleted == 0 && v.doc.isInbox != 1).toList();
    int count(TrafficStatus s) => active.where((v) => v.status == s).length;
    final overdue = count(TrafficStatus.overdue);
    final critical = count(TrafficStatus.critical);
    final warning = count(TrafficStatus.warning);
    final items = <PlannedNotification>[];

    DateTime nextDaily(int hour, int minute, {int? addDays}) {
      var candidate = DateTime(now.year, now.month, now.day + (addDays ?? 0), hour, minute);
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
        'Всего активных: ${active.where((v) => v.status.isActive).length}',
      ];
      items.add(PlannedNotification(
        id: digestId,
        at: nextDaily(digestHour, digestMinute),
        title: 'DocRadar · сводка по срокам',
        body: parts.join(' · '),
        payload: digestPayload,
        repeatDaily: true,
      ));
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

    String what(DocumentView v) {
      final due = v.effectiveDueDate;
      if (due == null) return v.title;
      return '${v.title} · срок ${formatDate(due)}';
    }

    final deadlineSorted = [...active]..sort((a, b) {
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
      if (v.status == TrafficStatus.archived || v.status == TrafficStatus.done) continue;

      // 1) Due-day notification at 09:00 local time.
      final dueMorning = nextDaily(digestHour, digestMinute, addDays: calendarDaysBetween(now, due));
      if (dueMorning.isAfter(now)) {
        items.add(PlannedNotification(
          id: stableId(v.id, 18000),
          at: dueMorning,
          title: v.status == TrafficStatus.overdue ? 'Срок истёк: ${v.title}' : 'Срок сегодня: ${v.title}',
          body: v.status == TrafficStatus.overdue
              ? daysLeftRu(v.traffic.daysLeft)
              : '${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''}',
          payload: 'docradar://doc/${v.id}',
        ));
      }

      // 2) Advance reminder N days before the deadline (not for overdue docs).
      if (reminder > 0 && v.status != TrafficStatus.overdue) {
        final remindDay = addCalendarDays(due, -reminder);
        final remindAt = nextDaily(digestHour, digestMinute, addDays: calendarDaysBetween(now, remindDay));
        if (remindAt.isAfter(now) && remindAt.isBefore(dueMorning)) {
          items.add(PlannedNotification(
            id: stableId(v.id, 10000),
            at: remindAt,
            title: 'Напоминание о сроке: ${v.title}',
            body: 'Осталось ${pluralRu(reminder, 'день', 'дня', 'дней')} · ${what(v)}',
            payload: 'docradar://doc/${v.id}',
          ));
        }
      }
    }
    return NotificationPlan(items: items, overdue: overdue, critical: critical, warning: warning);
  }

  /// Cancels obsolete scheduled notifications and applies [plan].
  Future<int> applyPlan(NotificationPlan plan) async {
    if (!_initialized) return 0;
    try {
      await _plugin.cancelAll();
      var scheduled = 0;
      for (final p in plan.items) {
        try {
          await _plugin.zonedSchedule(
            id: p.id,
            title: p.title,
            body: p.body,
            scheduledDate: tz.TZDateTime.from(p.at.toUtc(), tz.UTC),
            notificationDetails: _details(),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: p.payload,
            matchDateTimeComponents: p.repeatDaily ? DateTimeComponents.time : null,
          );
          scheduled++;
        } catch (e) {
          SafeLog.warn('Scheduling failed for ${p.id}: ${e.runtimeType}', name: 'notify');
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
        final file = File('${dir.path}${Platform.pathSeparator}last_urgent.txt');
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
      SafeLog.warn('Urgent notification failed: ${e.runtimeType}', name: 'notify');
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
      await HomeWidget.saveWidgetData<int>('updated', DateTime.now().millisecondsSinceEpoch);
      await HomeWidget.saveWidgetData<String>('summary', _homeWidgetSummary(plan));
      await HomeWidget.updateWidget(androidName: 'DocRadarWidgetProvider');
    } catch (e) {
      SafeLog.warn('Home widget update failed: ${e.runtimeType}', name: 'notify');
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
      SafeLog.warn('WorkManager registration failed: ${e.runtimeType}', name: 'notify');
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
      await plugin.initialize(settings: const InitializationSettings(android: android));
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
String encodeNotificationPayload(Map<String, Object?> payload) => jsonEncode(payload);
