import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../core/database/app_database.dart';
import '../../core/power/power_models.dart';
import '../../core/power/power_scheduler_service.dart';
import '../../core/telegram/tg_bridge_models.dart';
import '../../core/utils/dr_date.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Unified management screen for TZ v2.0 platform & bridge modules:
/// - OmniCore SDK attachment status / Standalone fallback
/// - Autonomous PC Power Scheduling (`OneClickPowerSetup`, schedules, guards, log)
/// - Telegram E2EE Bridge (5 topics, queue stats, signed control command test)
/// - Physical ASN QR separator sheets & Anti-Bitrot integrity check link
class PowerAndBridgeScreen extends StatefulWidget {
  const PowerAndBridgeScreen({super.key});

  @override
  State<PowerAndBridgeScreen> createState() => _PowerAndBridgeScreenState();
}

class _PowerAndBridgeScreenState extends State<PowerAndBridgeScreen> {
  final _tgChatCtrl = TextEditingController();
  final Map<TgTopicType, TextEditingController> _topicCtrls = {
    for (final t in TgTopicType.values) t: TextEditingController(),
  };
  List<PowerScheduleRow> _schedules = const [];
  List<PowerEventRow> _events = const [];
  TgQueueStats _tgStats = const TgQueueStats(pending: 0, sent: 0, failed: 0);
  PowerCapabilitiesReport? _caps;
  OneClickSetupResult? _lastSetup;
  bool _busy = false;
  bool _loaded = false;
  bool _capsRequested = false;

  @override
  void dispose() {
    _tgChatCtrl.dispose();
    for (final ctrl in _topicCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      final s = AppScope.read(context).settings;
      _tgChatCtrl.text = s.tgBridgeChatId;
      for (final t in TgTopicType.values) {
        final id = s.tgBridgeTopicIds[t.dbValue];
        if (id != null && id > 0) _topicCtrls[t]!.text = '$id';
      }
      _reload();
    }
  }

  Future<void> _reload({bool refreshCaps = false}) async {
    final c = AppScope.read(context);
    if (!c.isUnlocked) return;
    final scheds = await c.listPowerSchedules();
    final events = await c.listPowerEvents();
    final stats = await c.tgBridgeStats();
    if (!mounted) return;
    setState(() {
      _schedules = scheds;
      _events = events;
      _tgStats = stats;
    });
    if (refreshCaps || !_capsRequested) {
      _capsRequested = true;
      final caps = await c.diagnosePowerCapabilities();
      if (!mounted) return;
      setState(() => _caps = caps);
    }
  }

  Future<void> _runSetup() async {
    final c = AppScope.read(context);
    setState(() => _busy = true);
    final res = await c.runOneClickPowerSetup();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _lastSetup = res;
      _caps = res.capabilities;
    });
    showSnack(
      context,
      res.ok
          ? 'Автономное питание ПК настроено.'
          : 'Настройка выполнена частично — проверьте отчёт ниже.',
      error: !res.ok,
    );
  }

  Future<void> _addSchedule() async {
    final c = AppScope.read(context);
    var mode = PowerTriggerMode.dailyWeekdays;
    var policy = PowerCompletionPolicy.waitTasksWithCap;
    var target = TargetPowerState.hibernate;
    final exprCtrl = TextEditingController(text: '08:55');
    final durCtrl = TextEditingController(text: '555');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Новое расписание питания ПК'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<PowerTriggerMode>(
                    initialValue: mode,
                    decoration: const InputDecoration(labelText: 'Режим запуска'),
                    items: [
                      for (final m in PowerTriggerMode.values)
                        DropdownMenuItem(value: m, child: Text(m.labelRu)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setLocal(() {
                        mode = v;
                        exprCtrl.text = switch (v) {
                          PowerTriggerMode.dailyWeekdays => '08:55',
                          PowerTriggerMode.customDays => '1,3,5@08:55',
                          PowerTriggerMode.interval => '4',
                          PowerTriggerMode.oneShot =>
                            DateTime.now()
                                .add(const Duration(hours: 2))
                                .toUtc()
                                .toIso8601String(),
                        };
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: exprCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Время / выражение',
                      helperText: 'HH:MM, 1,3,5@HH:MM, часы или ISO UTC',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: durCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Окно активности (мин, 5–960)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<PowerCompletionPolicy>(
                    initialValue: policy,
                    decoration: const InputDecoration(
                      labelText: 'Политика завершения',
                    ),
                    items: [
                      for (final p in PowerCompletionPolicy.values)
                        DropdownMenuItem(value: p, child: Text(p.labelRu)),
                    ],
                    onChanged: (v) =>
                        setLocal(() => policy = v ?? PowerCompletionPolicy.waitTasksWithCap),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TargetPowerState>(
                    initialValue: target,
                    decoration: const InputDecoration(labelText: 'Целевое состояние'),
                    items: [
                      for (final t in TargetPowerState.values)
                        DropdownMenuItem(value: t, child: Text(t.labelRu)),
                    ],
                    onChanged: (v) =>
                        setLocal(() => target = v ?? TargetPowerState.hibernate),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    final expr = exprCtrl.text.trim();
    final dur = int.tryParse(durCtrl.text.trim()) ?? 60;
    exprCtrl.dispose();
    durCtrl.dispose();
    if (ok != true || expr.isEmpty) return;

    await c.savePowerSchedule(
      triggerMode: mode,
      cronOrTimeExpression: expr,
      activeDurationMinutes: dur,
      completionPolicy: policy,
      targetPowerState: target,
    );
    await _reload();
    if (mounted) showSnack(context, 'Расписание питания сохранено.');
  }

  Future<void> _printQrSeparator() async {
    final c = AppScope.read(context);
    final bytes = await c.buildAsnSeparatorPdf(count: 2);
    final saved = await saveBytesInteractive(
      fileName: 'docradar_qr_separators.pdf',
      bytes: bytes,
      mimeType: 'application/pdf',
      dialogTitle: 'Сохранить листы-разделители QR (PDF)',
    );
    if (saved && mounted) {
      showSnack(context, 'PDF с QR-разделителями сохранён.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final theme = Theme.of(context);
    final omni = c.omniCoreStatus;
    final win = c.powerWindow;
    final caps = _caps;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'Питание ПК, E2EE-мост и OmniCore',
                  subtitle:
                      'Автономные окна пробуждения Windows, Telegram E2EE-очередь, QR-разделители ASN и статус OmniCore SDK',
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () => context.go('/settings'),
                      icon: const Icon(Icons.arrow_back_rounded, size: 17),
                      label: const Text('К настройкам'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SectionCard(
                  key: const Key('omnicore-status-card'),
                  title: omni.isAttached
                      ? 'OmniCore Host: подключён'
                      : 'OmniCore SDK: автономный fallback-режим',
                  subtitle: omni.message,
                  icon: Icons.hub_outlined,
                  trailing: OutlinedButton.icon(
                    onPressed: () async {
                      await c.refreshOmniCoreStatus();
                      if (mounted) {
                        showSnack(context, c.omniCoreStatus.message);
                      }
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Обновить'),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        avatar: Icon(
                          omni.isAttached
                              ? Icons.check_circle_rounded
                              : Icons.dns_outlined,
                          size: 16,
                        ),
                        label: Text('module_id: ${omni.manifest.moduleId}'),
                      ),
                      Chip(
                        label: Text(
                          'privacy_default: ${omni.manifest.privacyDefault}',
                        ),
                      ),
                      for (final t in omni.manifest.telegramTopics)
                        Chip(
                          label: Text(t),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  key: const Key('power-module-card'),
                  title: 'Автономное управление питанием ПК',
                  subtitle:
                      'Таймеры RTC Wake, гибернация S4, Task Scheduler (-WakeToRun), UserActivityGuard (60 сек) и BatteryGuard (< 20%)',
                  icon: Icons.power_settings_new_rounded,
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        key: const Key('power-one-click-setup-btn'),
                        onPressed: _busy ? null : _runSetup,
                        icon: _busy
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.bolt_rounded, size: 17),
                        label: const Text('Настроить в 1 клик'),
                      ),
                      FilledButton.icon(
                        key: const Key('power-add-schedule-btn'),
                        onPressed: _addSchedule,
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('Расписание'),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (caps != null)
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Chip(
                              label: Text(
                                'S0 Modern Standby: ${caps.supportsS0ModernStandby ? 'да' : 'нет'}',
                              ),
                            ),
                            Chip(
                              label: Text(
                                'S3 Sleep: ${caps.supportsS3Sleep ? 'да' : 'нет'}',
                              ),
                            ),
                            Chip(
                              label: Text(
                                'S4 Hibernate: ${caps.supportsS4Hibernate ? 'да' : 'нет'}',
                              ),
                            ),
                            Chip(
                              label: Text(
                                'RTC Wake: ${caps.wakeTimersEnabled ? 'вкл' : 'выкл'}',
                              ),
                            ),
                          ],
                        ),
                      if (_lastSetup != null) ...[
                        const SizedBox(height: 10),
                        for (final step in _lastSetup!.steps)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              step.ok
                                  ? Icons.check_circle_rounded
                                  : Icons.info_outline_rounded,
                              size: 18,
                              color: step.ok
                                  ? const Color(0xFF15803D)
                                  : theme.colorScheme.error,
                            ),
                            title: Text(step.name),
                            subtitle: Text(step.message),
                          ),
                      ],
                      if (c.lastPowerDecision?.action ==
                          PowerTickAction.countdownWarning) ...[
                        const SizedBox(height: 10),
                        Container(
                          key: const Key('power-countdown-banner'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Переход в гибернацию через ${c.lastPowerDecision!.countdownSeconds ?? 60} сек',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () => c.extendPowerWindow(30),
                                child: const Text('Продлить +30 мин'),
                              ),
                              FilledButton.tonal(
                                onPressed: () => c.cancelPowerSleep(),
                                child: const Text('Отменить'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (win.active) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Активное окно до ${win.endsAtUtc != null ? formatDateTime(win.endsAtUtc!.toLocal()) : '—'}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () => c.extendPowerWindow(30),
                                child: const Text('Продлить +30 мин'),
                              ),
                              OutlinedButton(
                                onPressed: () => c.cancelPowerSleep(),
                                child: const Text('Отменить сон'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (_schedules.isEmpty)
                        Text(
                          'Расписаний пока нет. Добавьте окно пробуждения (например, Пн–Пт 08:55 на 555 мин).',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        for (final s in _schedules)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              s.isEnabled == 1
                                  ? Icons.schedule_rounded
                                  : Icons.schedule_send_outlined,
                            ),
                            title: Text(
                              '${PowerTriggerMode.fromDb(s.triggerMode).labelRu} · ${s.cronOrTimeExpression}',
                            ),
                            subtitle: Text(
                              'Окно: ${s.activeDurationMinutes} мин · '
                              '${PowerCompletionPolicy.fromDb(s.completionPolicy).labelRu} → '
                              '${TargetPowerState.fromDb(s.targetPowerState).labelRu}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Запустить окно сейчас',
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  onPressed: () async {
                                    await c.startPowerWindowNow(s);
                                    await _reload();
                                    if (mounted) {
                                      showSnack(
                                        context,
                                        'Окно активности запущено на ${s.activeDurationMinutes} мин.',
                                      );
                                    }
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Удалить расписание',
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  onPressed: () async {
                                    await c.deletePowerSchedule(s.id);
                                    await _reload();
                                  },
                                ),
                              ],
                            ),
                          ),
                      if (_events.isNotEmpty) ...[
                        const Divider(),
                        Text(
                          'Журнал событий питания',
                          style: theme.textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        for (final e in _events.take(8))
                          Text(
                            '${formatDateTime(DateTime.fromMillisecondsSinceEpoch(e.timestampUtc).toLocal())} · ${e.eventType}',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  key: const Key('tg-bridge-card'),
                  title: 'Telegram E2EE-мост (5 топиков супергруппы)',
                  subtitle:
                      'Шифрование XChaCha20-Poly1305 + паддинг 64 КиБ + псевдонимизация dr_<hash>.bin + Ed25519 Anti-Replay',
                  icon: Icons.send_and_archive_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Chip(label: Text('В очереди: ${_tgStats.pending}')),
                          Chip(label: Text('Отправлено: ${_tgStats.sent}')),
                          Chip(label: Text('Ошибок: ${_tgStats.failed}')),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _tgChatCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Chat ID супергруппы Telegram',
                          hintText: '-1001234567890 (Bot Token задаётся в «Настройки → Telegram»)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final t in TgTopicType.values)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.tag_rounded, size: 17),
                                  title: Text(t.hashtag),
                                  subtitle: Text(t.labelRu),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 120,
                                child: TextField(
                                  controller: _topicCtrls[t],
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Thread ID',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              final map = <String, int>{};
                              for (final entry in _topicCtrls.entries) {
                                final parsed = int.tryParse(
                                  entry.value.text.trim(),
                                );
                                if (parsed != null && parsed > 0) {
                                  map[entry.key.dbValue] = parsed;
                                }
                              }
                              await c.updateSettings((s) {
                                s.tgBridgeChatId = _tgChatCtrl.text.trim();
                                s.tgBridgeTopicIds = map;
                              });
                              if (mounted) {
                                showSnack(
                                  context,
                                  'Настройки Telegram E2EE-моста сохранены.',
                                );
                              }
                            },
                            icon: const Icon(Icons.save_outlined, size: 16),
                            label: const Text('Сохранить настройки моста'),
                          ),
                          OutlinedButton.icon(
                            key: const Key('tg-enqueue-status-btn'),
                            onPressed: () async {
                              await c.enqueueSignedControlCommand(
                                TgRemoteCommand.status,
                              );
                              await _reload();
                              if (mounted) {
                                showSnack(
                                  context,
                                  'Подписанная команда STATUS добавлена в #dr_control.',
                                );
                              }
                            },
                            icon: const Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                            ),
                            label: const Text(
                              'Поставить тест-команду STATUS (Ed25519)',
                            ),
                          ),
                          FilledButton.icon(
                            key: const Key('tg-flush-queue-btn'),
                            onPressed: () async {
                              final res = await c.flushTgBridgeQueue();
                              await _reload();
                              if (mounted) {
                                showSnack(
                                  context,
                                  res.error ??
                                      'Отправлено: ${res.sent}, отложено: ${res.deferred}, ошибок: ${res.failed}.',
                                  error: res.error != null || res.failed > 0,
                                );
                              }
                            },
                            icon: const Icon(Icons.send_rounded, size: 16),
                            label: const Text('Отправить очередь сейчас'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'Физический архив: ASN, QR-разделители и скраббинг',
                  subtitle:
                      'Сквозная нумерация бумажных дел (paperless-ngx) и проверка целостности шифроблобов (anti-bitrot)',
                  icon: Icons.qr_code_2_rounded,
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        key: const Key('asn-print-separator-btn'),
                        onPressed: _printQrSeparator,
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                        label: const Text('Печать QR-разделителя (PDF)'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.go('/settings'),
                        icon: const Icon(Icons.health_and_safety_outlined, size: 17),
                        label: const Text('Проверка целостности (Vault Health)'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
