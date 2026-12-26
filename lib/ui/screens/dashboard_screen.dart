import 'dart:io' show File, Platform;

import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/app_version.dart';
import '../../core/calendar/deadline_calendar.dart';
import '../../core/calendar/financial_calendar.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/database/app_database.dart';
import '../../core/tunnel/tunnel_state.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../features/archive/presentation/widgets/pc_connection_badge.dart';
import '../../services/update_service.dart';
import '../widgets/common.dart';
import '../widgets/new_document_dialog.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  Future<void> _newDocument(BuildContext context) async {
    final view = await showNewDocumentDialog(context);
    if (view != null && context.mounted) {
      showSnack(context, 'Документ «${view.title}» создан.');
      context.go('/doc/${view.id}');
    }
  }

  Future<void> _onUpdatePressed(
    BuildContext context,
    AppController controller,
  ) async {
    if (controller.updateChecking) return;
    if (controller.availableUpdate != null) {
      await _installUpdate(context, controller);
      return;
    }
    final res = await controller.checkForUpdates(
      silent: false,
      forceOnline: true,
    );
    if (!context.mounted) return;
    if (res.hasUpdate && controller.availableUpdate != null) {
      await _installUpdate(context, controller);
    } else if (res.status == UpdateCheckStatus.upToDate) {
      showSnack(
        context,
        'Установлена актуальная версия $appVersionName (сборка $appVersionCode).',
      );
    } else {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(res.message),
          action: SnackBarAction(
            label: 'Из файла',
            onPressed: () => _pickAndInstallUpdateFile(context, controller),
          ),
        ),
      );
    }
  }

  Future<void> _pickAndInstallUpdateFile(
    BuildContext context,
    AppController controller,
  ) async {
    final isAndroid = !kIsWeb && Platform.isAndroid;
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: isAndroid ? const ['apk'] : const ['zip'],
        dialogTitle: isAndroid
            ? 'Выберите APK обновления DocRadar'
            : 'Выберите ZIP-архив обновления DocRadar',
      );
      if (picked.isEmpty || !context.mounted) return;
      final pf = picked.first;
      File file;
      File? tempCopy;
      if (pf.path != null && File(pf.path!).existsSync()) {
        file = File(pf.path!);
      } else {
        final bytes = await pf.readAsBytes();
        final tmp = File(
          p.join(
            controller.updatePickedFolder.path,
            pf.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_'),
          ),
        );
        tmp.parent.createSync(recursive: true);
        await tmp.writeAsBytes(bytes, flush: true);
        file = tmp;
        tempCopy = tmp;
      }
      final res = await controller.prepareLocalUpdateFile(file);
      if (tempCopy != null && tempCopy.existsSync()) {
        try {
          tempCopy.deleteSync();
        } catch (_) {}
      }
      if (!context.mounted) return;
      if (!res.hasUpdate) {
        showSnack(context, res.message, error: true);
        return;
      }
      await _installUpdate(context, controller);
    } catch (e) {
      if (context.mounted) {
        showSnack(
          context,
          'Не удалось выбрать файл обновления: $e',
          error: true,
        );
      }
    }
  }

  Future<void> _installUpdate(
    BuildContext context,
    AppController controller,
  ) async {
    final cand = controller.availableUpdate;
    if (cand == null) return;
    final isAndroid = !kIsWeb && Platform.isAndroid;
    final manifestNote = cand.hasManifest
        ? ''
        : ' (без манифеста — проверена структура и SHA-256)';
    final message = isAndroid
        ? 'Обновление ${cand.version} (сборка ${cand.buildNumber})$manifestNote установится поверх текущей версии через системный установщик Android (APK). Все документы, хранилище, база данных, биометрия и настройки полностью сохранятся.'
        : 'Обновление ${cand.version} (сборка ${cand.buildNumber})$manifestNote установится поверх текущей версии без переустановки. Все документы, зашифрованное хранилище, база данных, ключи и настройки полностью сохранятся. Приложение закроет хранилище, обновит файлы и автоматически перезапустится.';
    final ok = await confirmAction(
      context,
      title: 'Установить обновление ${cand.version}?',
      message: message,
      confirmLabel: 'Установить',
    );
    if (!ok || !context.mounted) return;
    final res = await controller.installAvailableUpdate();
    if (!context.mounted) return;
    final snack = res.permissionRequired
        ? '${res.message} После выдачи разрешения нажмите «Обновить» ещё раз.'
        : res.message;
    showSnack(context, snack, error: !res.ok);
  }

  Future<void> _onWebServerPressed(
    BuildContext context,
    AppController controller,
  ) async {
    if (!controller.webAccessActive) {
      final err = await controller.startWebAccess();
      if (!context.mounted) return;
      if (err != null) {
        showSnack(context, err, error: true);
      } else {
        final url =
            controller.webAccessPublicUrl ?? controller.webAccessLocalUrl ?? '';
        final pin = controller.currentWebAccessPin;
        showSnack(
          context,
          controller.tunnelState.status == TunnelStatus.online
              ? 'Веб-сервер запущен: $url · PIN: $pin'
              : 'Локальный сервер запущен ($url). Автоподдержание туннеля активно · PIN: $pin',
        );
      }
      return;
    }
    await _showWebServerStatusDialog(context, controller);
  }

  Future<void> _showWebServerStatusDialog(
    BuildContext context,
    AppController controller,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (ctx, _) {
          final tunnel = controller.tunnelState;
          final publicUrl = controller.webAccessPublicUrl;
          final localUrl = controller.webAccessLocalUrl;
          final link = publicUrl ?? localUrl ?? '';
          final pin = controller.currentWebAccessPin;
          final online = tunnel.status == TunnelStatus.online;
          final theme = Theme.of(ctx);
          return AlertDialog(
            title: Row(
              children: [
                Icon(
                  online ? Icons.cloud_done_rounded : Icons.sync_rounded,
                  color: online
                      ? DocRadarColors.trafficOk
                      : DocRadarColors.trafficWarning,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('Веб-сервер DocRadar')),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    online
                        ? 'Публичный HTTPS-доступ активен'
                        : 'Локальный сервер активен · автовосстановление туннеля…',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (publicUrl != null)
                    SelectableText(
                      'Публичный URL: $publicUrl',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'DocRadarMono',
                      ),
                    ),
                  if (localUrl != null)
                    SelectableText(
                      'Локальный URL: $localUrl',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'DocRadarMono',
                      ),
                    ),
                  const SizedBox(height: 8),
                  SelectableText(
                    'PIN веб-сессии: $pin',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: 'DocRadarMono',
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: DocRadarColors.trafficOk,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Автоподдержание включено: сервер и туннель перезапускаются при сбое до ручной остановки.',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (controller.webAccessMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      controller.webAccessMessage!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Закрыть'),
              ),
              OutlinedButton.icon(
                onPressed: link.isEmpty
                    ? null
                    : () async {
                        await ClipboardGuard.copy(
                          'DocRadar Web: $link\nPIN веб-сессии: $pin',
                        );
                        if (ctx.mounted) {
                          showSnack(ctx, 'Ссылка и PIN скопированы.');
                        }
                      },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Ссылка + PIN'),
              ),
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  context.go('/web-access');
                },
                child: const Text('Настройки'),
              ),
              FilledButton.icon(
                key: const Key('dashboard-web-server-stop'),
                style: FilledButton.styleFrom(
                  backgroundColor: DocRadarColors.trafficOverdue,
                ),
                onPressed: () async {
                  await controller.stopWebAccess();
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) {
                    showSnack(context, 'Веб-сервер и туннель остановлены.');
                  }
                },
                icon: const Icon(Icons.power_settings_new_rounded, size: 16),
                label: const Text('Остановить сервер'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    // The router can rebuild one frame while the vault is being locked; never
    // touch the closed repository during that transition.
    if (!controller.isUnlocked) return const SizedBox.shrink();
    final repo = controller.repo;
    final theme = Theme.of(context);
    final views = controller.activeViews;
    final counts = repo.statusCounts(views);
    final overdue = counts[TrafficStatus.overdue] ?? 0;
    final critical = counts[TrafficStatus.critical] ?? 0;
    final warning = counts[TrafficStatus.warning] ?? 0;
    final inProgress = counts[TrafficStatus.inProgress] ?? 0;
    final ok = counts[TrafficStatus.ok] ?? 0;
    final done = counts[TrafficStatus.done] ?? 0;
    final today = repo.today;
    final urgent = views
        .where(
          (v) =>
              v.status == TrafficStatus.overdue ||
              v.status == TrafficStatus.critical ||
              v.status == TrafficStatus.warning ||
              v.status == TrafficStatus.inProgress,
        )
        .toList();
    final upcoming =
        views
            .where(
              (v) =>
                  v.effectiveDueDate != null &&
                  v.status != TrafficStatus.done &&
                  v.status != TrafficStatus.archived,
            )
            .toList()
          ..sort(
            (a, b) =>
                a.status == TrafficStatus.overdue &&
                    b.status != TrafficStatus.overdue
                ? -1
                : (b.status == TrafficStatus.overdue &&
                          a.status != TrafficStatus.overdue
                      ? 1
                      : a.effectiveDueDate!.compareTo(b.effectiveDueDate!)),
          );
    final budgetTotals = <String, double>{};
    for (final v in views) {
      if (v.status == TrafficStatus.done ||
          v.status == TrafficStatus.archived) {
        continue;
      }
      final cost = v.effectiveCost;
      if (cost == null || cost == 0) continue;
      final code = v.effectiveCurrency;
      budgetTotals[code] = (budgetTotals[code] ?? 0) + cost;
    }
    final pinnedViews = controller.pinnedViews;
    final pendingOcr = controller.pendingOcrAttachments;
    final topUpcoming = upcoming.take(8).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        final contentWidth = constraints.maxWidth > 1280
            ? 1280.0
            : constraints.maxWidth;
        final tileWidth = wide
            ? (contentWidth - pad * 2 - 36) / 4
            : (contentWidth - pad * 2 - 12) / 2;
        return RefreshIndicator(
          onRefresh: () => controller.refresh(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PageHeader(
                        title: 'Обзор',
                        subtitle:
                            '${formatDateLongRu(today)} · ${controller.device.name}',
                        actions: [
                          if (!kIsWeb &&
                              (Platform.isWindows ||
                                  Platform.isLinux ||
                                  Platform.isMacOS))
                            controller.webAccessBusy
                                ? FilledButton.tonalIcon(
                                    key: const Key(
                                      'dashboard-web-server-button',
                                    ),
                                    onPressed: () => context.go('/web-access'),
                                    icon: const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    label: const Text('Запуск сервера…'),
                                  )
                                : controller.webAccessActive
                                ? FilledButton.tonalIcon(
                                    key: const Key(
                                      'dashboard-web-server-button',
                                    ),
                                    onPressed: () => _onWebServerPressed(
                                      context,
                                      controller,
                                    ),
                                    icon: Icon(
                                      controller.tunnelState.status ==
                                              TunnelStatus.online
                                          ? Icons.cloud_done_rounded
                                          : Icons.sync_rounded,
                                      size: 18,
                                      color:
                                          controller.tunnelState.status ==
                                              TunnelStatus.online
                                          ? DocRadarColors.trafficOk
                                          : DocRadarColors.trafficWarning,
                                    ),
                                    label: Text(
                                      controller.tunnelState.status ==
                                              TunnelStatus.online
                                          ? 'Сервер активен'
                                          : 'Переподключение…',
                                    ),
                                  )
                                : OutlinedButton.icon(
                                    key: const Key(
                                      'dashboard-web-server-button',
                                    ),
                                    onPressed: () => _onWebServerPressed(
                                      context,
                                      controller,
                                    ),
                                    icon: const Icon(
                                      Icons.cloud_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Веб-сервер'),
                                  ),
                          if (!kIsWeb)
                            controller.updateChecking
                                ? FilledButton.tonalIcon(
                                    key: const Key('dashboard-update-button'),
                                    onPressed: null,
                                    icon: const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    label: const Text('Обновление…'),
                                  )
                                : controller.availableUpdate != null
                                ? FilledButton.tonalIcon(
                                    key: const Key('dashboard-update-button'),
                                    onPressed: () =>
                                        _onUpdatePressed(context, controller),
                                    icon: const Icon(
                                      Icons.system_update_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      'Обновить (${controller.availableUpdate!.version})',
                                    ),
                                  )
                                : OutlinedButton.icon(
                                    key: const Key('dashboard-update-button'),
                                    onPressed: () =>
                                        _onUpdatePressed(context, controller),
                                    icon: const Icon(
                                      Icons.system_update_alt_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Обновить'),
                                  ),
                          OutlinedButton.icon(
                            onPressed: () => context.go('/scan'),
                            icon: const Icon(
                              Icons.document_scanner_outlined,
                              size: 18,
                            ),
                            label: const Text('Сканер'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _newDocument(context),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Новый документ'),
                          ),
                          FilledButton.icon(
                            onPressed: () => context.go('/inbox'),
                            icon: const Icon(
                              Icons.file_upload_outlined,
                              size: 18,
                            ),
                            label: const Text('Загрузить файлы'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (!kIsWeb && Platform.isAndroid) ...[
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: PcConnectionBadge(),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _HeroBanner(
                        overdue: overdue,
                        critical: critical,
                        warning: warning,
                        inbox: controller.inboxViews.length,
                        total: views.length,
                        onInbox: () => context.go('/inbox'),
                      ),
                      if (!kIsWeb &&
                          (Platform.isWindows ||
                              Platform.isLinux ||
                              Platform.isMacOS) &&
                          controller.webAccessActive) ...[
                        const SizedBox(height: 12),
                        _WebServerActiveBanner(
                          controller: controller,
                          onSettings: () => context.go('/web-access'),
                          onStop: () async {
                            await controller.stopWebAccess();
                            if (context.mounted) {
                              showSnack(
                                context,
                                'Веб-сервер и туннель остановлены.',
                              );
                            }
                          },
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: tileWidth,
                            child: MetricTile(
                              label: 'Просрочено',
                              value: '$overdue',
                              icon: Icons.error_rounded,
                              color: DocRadarColors.trafficOverdue,
                              caption: overdue > 0
                                  ? 'Требуется немедленно'
                                  : 'Просрочек нет',
                              onTap: () =>
                                  context.go('/registry?filter=overdue'),
                            ),
                          ),
                          SizedBox(
                            width: tileWidth,
                            child: MetricTile(
                              label: 'Критично',
                              value: '$critical',
                              icon: Icons.local_fire_department_rounded,
                              color: DocRadarColors.trafficCritical,
                              caption: 'Порог близко',
                              onTap: () =>
                                  context.go('/registry?filter=critical'),
                            ),
                          ),
                          SizedBox(
                            width: tileWidth,
                            child: MetricTile(
                              label: 'Внимание',
                              value: '$warning',
                              icon: Icons.warning_amber_rounded,
                              color: DocRadarColors.trafficWarning,
                              caption: 'Скоро срок',
                              onTap: () =>
                                  context.go('/registry?filter=warning'),
                            ),
                          ),
                          SizedBox(
                            width: tileWidth,
                            child: MetricTile(
                              label: 'В работе',
                              value: '$inProgress',
                              icon: Icons.hourglass_top_rounded,
                              color: DocRadarColors.trafficInProgress,
                              caption: 'Отмечено вами',
                              onTap: () =>
                                  context.go('/registry?filter=in_progress'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      AdaptiveTwoPane(
                        breakpoint: 1040,
                        leftFlex: 5,
                        rightFlex: 6,
                        left: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SectionCard(
                              title: 'Структура сроков',
                              subtitle: 'Активные документы реестра',
                              icon: Icons.donut_large_rounded,
                              child: counts.values.every((c) => c == 0)
                                  ? const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      child: EmptyState(
                                        icon: Icons.traffic_rounded,
                                        title: 'Пока нет документов',
                                        message: 'Загрузите сканы или создайте первую карточку — светофор сам рассчитает сроки.',
                                      ),
                                    )
                                  : _StatusDonut(
                                      counts: counts,
                                      total: views.length,
                                    ),
                            ),
                            const SizedBox(height: 16),
                            SectionCard(
                              title: 'Быстрые действия',
                              icon: Icons.bolt_rounded,
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  _QuickAction(
                                    icon: Icons.inbox_rounded,
                                    label:
                                        'Разобрать входящие${controller.inboxViews.isEmpty ? '' : ' (${controller.inboxViews.length})'}',
                                    onTap: () => context.go('/inbox'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.rule_folder_rounded,
                                    label: 'Досье и комплектность',
                                    onTap: () => context.go('/dossiers'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.document_scanner_outlined,
                                    label: 'Сканер документов',
                                    onTap: () => context.go('/scan'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.calculate_outlined,
                                    label: 'Калькулятор сроков',
                                    onTap: () => context.go('/calculator'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.file_copy_outlined,
                                    label: 'Дубликаты',
                                    onTap: () => context.go('/duplicates'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.bookmarks_outlined,
                                    label: 'Шаблоны карточек',
                                    onTap: () => context.go('/templates'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.sell_outlined,
                                    label: 'Теги и метки',
                                    onTap: () => context.go('/tags'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.insert_chart_rounded,
                                    label: 'Отчёты XLSX / PDF / ICS',
                                    onTap: () => context.go('/reports'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.history_rounded,
                                    label: 'Журнал действий',
                                    onTap: () => context.go('/audit'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.sync_rounded,
                                    label: 'Синхронизация с телефоном',
                                    onTap: () => context.go('/sync'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.settings_backup_restore_rounded,
                                    label: 'Резервные копии',
                                    onTap: () => context.go('/settings'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.help_outline_rounded,
                                    label: 'Справка и OCR',
                                    onTap: () => context.go('/help'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.new_releases_outlined,
                                    label: 'Релизы GitHub',
                                    onTap: () => context.go('/releases'),
                                  ),
                                  _QuickAction(
                                    icon: Icons.lock_rounded,
                                    label: 'Panic Lock сейчас',
                                    onTap: controller.panicLock,
                                    danger: true,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        right: SectionCard(
                          title: 'Ближайшие сроки',
                          subtitle: urgent.isEmpty
                              ? 'Нет срочных задач — всё под контролем'
                              : '${urgent.length} ${pluralRu(urgent.length, 'документ требует', 'документа требуют', 'документов требуют')} внимания',
                          icon: Icons.schedule_rounded,
                          trailing: upcoming.isEmpty
                              ? null
                              : TextButton(
                                  onPressed: () => context.go('/registry'),
                                  child: const Text('Весь реестр'),
                                ),
                          child: upcoming.isEmpty
                              ? const EmptyState(
                                  icon: Icons.event_available_rounded,
                                  title: 'Сроки не назначены',
                                  message: 'Укажите дату срока в карточке документа, и он появится в этом списке.',
                                )
                              : Column(
                                  children: [
                                    for (final v in topUpcoming) ...[
                                      _DeadlineRow(
                                        view: v,
                                        onTap: () => context.go('/doc/${v.id}'),
                                      ),
                                      if (v != topUpcoming.last)
                                        const Divider(height: 1),
                                    ],
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _MiniStat(
                            icon: Icons.verified_rounded,
                            label: 'В норме',
                            value: '$ok',
                            color: DocRadarColors.trafficOk,
                          ),
                          _MiniStat(
                            icon: Icons.task_alt_rounded,
                            label: 'Исполнено',
                            value: '$done',
                            color: DocRadarColors.trafficNeutral,
                          ),
                          _MiniStat(
                            icon: Icons.payments_outlined,
                            label: 'Оценочная стоимость активных',
                            value: formatCurrencyTotals(budgetTotals),
                            color: theme.colorScheme.primary,
                          ),
                          _MiniStat(
                            icon: Icons.notifications_active_outlined,
                            label: 'Напоминаний запланировано',
                            value: '${controller.notificationsScheduled}',
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                      if (controller.updateChecking ||
                          controller.updateProgress != null) ...[
                        const SizedBox(height: 12),
                        _UpdateProgressBanner(
                          progress: controller.updateProgress,
                        ),
                      ],
                      if (controller.availableUpdate != null) ...[
                        const SizedBox(height: 12),
                        _UpdateAvailableBanner(
                          candidate: controller.availableUpdate!,
                          installing: controller.updateChecking,
                          onInstall: () => _installUpdate(context, controller),
                          onSettings: () => context.go('/settings'),
                          onReleases: () => context.go('/releases'),
                        ),
                      ] else if (controller.releaseHasUpdate) ...[
                        const SizedBox(height: 12),
                        _CachedReleaseBanner(
                          manifest: controller.cachedReleaseManifest!,
                          onOpen: () => context.go('/releases'),
                          onCheck: () => controller.checkForUpdates(),
                        ),
                      ],
                      if (pendingOcr.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _PendingOcrBanner(
                          count: pendingOcr.length,
                          busy: controller.busy,
                          onRun: () async {
                            final summary = await controller
                                .runPendingOcrQueue();
                            if (context.mounted) {
                              showSnack(
                                context,
                                summary.messageRu,
                                error:
                                    summary.failed > 0 ||
                                    summary.unavailable > 0,
                              );
                            }
                          },
                        ),
                      ],
                      if (controller.notificationPlan != null &&
                          (controller.notificationPlan!.overdue > 0 ||
                              controller.notificationPlan!.critical > 0)) ...[
                        const SizedBox(height: 16),
                        _AlertBanner(
                          overdue: controller.notificationPlan!.overdue,
                          critical: controller.notificationPlan!.critical,
                          text:
                              controller.notificationPlan!.urgentSummary ??
                              'Есть документы, требующие внимания',
                          onView: () => context.go('/registry?filter=overdue'),
                        ),
                      ],
                      if (controller.lockedPrivateWorkspaces.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _LockedWorkspacesCard(
                          workspaces: controller.lockedPrivateWorkspaces,
                        ),
                      ],
                      const SizedBox(height: 16),
                      _AttentionCard(
                        views: views,
                        today: today,
                        custodyOverdue: views
                            .where((v) => v.isCustodyReturnOverdue(today))
                            .toList(),
                        letters: views
                            .where(
                              (v) =>
                                  v.doc.docType == 'correspondence' &&
                                  v.status.isActive &&
                                  v.status != TrafficStatus.overdue &&
                                  v.doc.isInbox != 1,
                            )
                            .toList(),
                        submissionWindow: views
                            .where((v) => v.inSubmissionWindow)
                            .toList(),
                        next14:
                            views.where((v) {
                              final d = v.effectiveDueDate;
                              if (d == null || !v.status.isActive) return false;
                              final diff = calendarDaysBetween(today, d);
                              return diff >= 0 && diff <= 14;
                            }).toList()..sort(
                              (a, b) => a.effectiveDueDate!.compareTo(
                                b.effectiveDueDate!,
                              ),
                            ),
                      ),
                      const SizedBox(height: 16),
                      if (pinnedViews.isNotEmpty) ...[
                        _PinnedDocumentsCard(
                          views: pinnedViews,
                          onUnpin: (id) async {
                            await controller.togglePinnedDocument(id);
                            if (context.mounted) {
                              showSnack(
                                context,
                                'Документ откреплён от обзора.',
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                      ],
                      const _DeadlineCalendarCard(),
                      const SizedBox(height: 16),
                      _DataHealthCard(
                        key: const Key('dashboard-data-health-card'),
                        views: views,
                        calendarMaxYear: controller.calendar.data.maxYear,
                      ),
                      const SizedBox(height: 16),
                      const _UpcomingExpensesCard(),
                      const SizedBox(height: 16),
                      const _HorizonCard(),
                      const SizedBox(height: 16),
                      _PinnedDossiersCard(
                        dossiers: controller.dossiers
                            .where((d) => d.isPinned == 1)
                            .toList(),
                      ),
                      const SizedBox(height: 16),
                      _SystemStatusCard(
                        lastBackupAt: controller.settings.lastBackupAt,
                        syncFolderSet: controller.settings.syncFolderPath
                            .trim()
                            .isNotEmpty,
                        onSync: () => context.go('/sync'),
                        onSettings: () => context.go('/settings'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PendingOcrBanner extends StatelessWidget {
  const _PendingOcrBanner({
    required this.count,
    required this.busy,
    required this.onRun,
  });
  final int count;
  final bool busy;
  final Future<void> Function() onRun;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 560;
          final text = Row(
            children: [
              SoftIcon(
                icon: Icons.document_scanner_outlined,
                size: 38,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ожидают распознавания: $count ${pluralRu(count, 'вложение', 'вложения', 'вложений')}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'OCR выполняется офлайн и заполнит реквизиты карточки автоматически. Прогресс можно отменить в верхней полосе.',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          final button = FilledButton.icon(
            onPressed: busy ? null : onRun,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.playlist_play_rounded, size: 18),
            label: Text(busy ? 'Распознавание…' : 'Распознать'),
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: 10), button],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 12),
              button,
            ],
          );
        },
      ),
    );
  }
}

class _PinnedDocumentsCard extends StatelessWidget {
  const _PinnedDocumentsCard({required this.views, required this.onUnpin});
  final List<DocumentView> views;
  final Future<void> Function(String id) onUnpin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = views.take(8).toList();
    return SectionCard(
      title: 'Закреплённые документы',
      subtitle: views.length > shown.length
          ? 'Показаны первые ${shown.length} из ${views.length}'
          : 'Быстрый доступ к важным карточкам — закрепляйте документы в меню «Ещё» карточки',
      icon: Icons.push_pin_rounded,
      trailing: Text(
        '${views.length}',
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w800,
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.go('/doc/${shown[i].id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    SoftIcon(
                      icon: docTypeIconData(shown[i].doc.docType),
                      color: shown[i].status.color,
                      size: 36,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shown[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            deadlineSummary(shown[i]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(status: shown[i].status, compact: true),
                    IconButton(
                      tooltip: 'Открепить от обзора',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onUnpin(shown[i].id),
                      icon: const Icon(Icons.push_pin_rounded, size: 18),
                    ),
                  ],
                ),
              ),
            ),
            if (i < shown.length - 1) const Divider(height: 1),
          ],
        ],
      ),
    );
  }
}

class _WebServerActiveBanner extends StatelessWidget {
  const _WebServerActiveBanner({
    required this.controller,
    required this.onSettings,
    required this.onStop,
  });

  final AppController controller;
  final VoidCallback onSettings;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tunnel = controller.tunnelState;
    final online = tunnel.status == TunnelStatus.online;
    final color = online
        ? DocRadarColors.trafficOk
        : DocRadarColors.trafficWarning;
    final url =
        controller.webAccessPublicUrl ?? controller.webAccessLocalUrl ?? '';
    final pin = controller.currentWebAccessPin;
    return Container(
      key: const Key('dashboard-web-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                online ? Icons.cloud_done_rounded : Icons.sync_rounded,
                size: 18,
                color: color,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      online
                          ? 'Публичный HTTPS-доступ активен'
                          : 'Локальный сервер активен · автовосстановление туннеля…',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      [
                        if (url.isNotEmpty) url,
                        'PIN: $pin',
                        'Автоподдержание 15с/30с',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: url.isEmpty
                    ? null
                    : () async {
                        await ClipboardGuard.copy(
                          'DocRadar Web: $url\nPIN веб-сессии: $pin',
                        );
                        if (context.mounted) {
                          showSnack(context, 'Ссылка и PIN скопированы.');
                        }
                      },
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Ссылка + PIN'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
              OutlinedButton(
                onPressed: onSettings,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Настройки'),
              ),
              FilledButton.icon(
                key: const Key('dashboard-web-banner-stop'),
                onPressed: onStop,
                style: FilledButton.styleFrom(
                  backgroundColor: DocRadarColors.trafficOverdue,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.power_settings_new_rounded, size: 15),
                label: const Text('Остановить'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UpdateProgressBanner extends StatelessWidget {
  const _UpdateProgressBanner({this.progress});
  final UpdateProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = progress;
    final total = p?.totalBytes;
    final received = p?.receivedBytes ?? 0;
    final sizeText = total != null && total > 0
        ? '${(received / (1024 * 1024)).toStringAsFixed(1)} / ${(total / (1024 * 1024)).toStringAsFixed(1)} МБ'
        : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  p?.message ?? 'Проверка обновлений…',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (sizeText != null)
                Text(
                  sizeText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(value: p?.fraction),
          ),
        ],
      ),
    );
  }
}

class _UpdateAvailableBanner extends StatelessWidget {
  const _UpdateAvailableBanner({
    required this.candidate,
    required this.installing,
    required this.onInstall,
    required this.onSettings,
    required this.onReleases,
  });
  final UpdateCandidate candidate;
  final bool installing;
  final VoidCallback onInstall;
  final VoidCallback onSettings;
  final VoidCallback onReleases;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SoftIcon(
            icon: Icons.system_update_rounded,
            size: 38,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Доступно обновление DocRadar ${candidate.version}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Сборка ${candidate.buildNumber} · проверено по SHA-256 · ${candidate.spec.fileName}${candidate.notes.trim().isEmpty ? '' : ' · ${candidate.notes.trim()}'}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      onPressed: installing ? null : onInstall,
                      icon: const Icon(
                        Icons.system_update_alt_rounded,
                        size: 17,
                      ),
                      label: const Text('Установить'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onReleases,
                      icon: const Icon(Icons.new_releases_outlined, size: 16),
                      label: const Text('Релизы GitHub'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onSettings,
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      label: const Text('Настройки обновлений'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CachedReleaseBanner extends StatelessWidget {
  const _CachedReleaseBanner({
    required this.manifest,
    required this.onOpen,
    required this.onCheck,
  });

  final UpdateManifest manifest;
  final VoidCallback onOpen;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.secondary.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SoftIcon(
            icon: Icons.new_releases_rounded,
            size: 38,
            color: theme.colorScheme.secondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Доступна версия DocRadar ${manifest.version} (сборка ${manifest.buildNumber})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Манифест получен из кэша релизов GitHub. Нажмите «Проверить обновления», чтобы скачать пакет с проверкой SHA-256, или откройте вкладку релизов.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      onPressed: onCheck,
                      icon: const Icon(Icons.system_update_rounded, size: 17),
                      label: const Text('Проверить обновления'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onOpen,
                      icon: const Icon(Icons.new_releases_outlined, size: 16),
                      label: const Text('Релизы GitHub'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DeadlineCalendarCard extends StatefulWidget {
  const _DeadlineCalendarCard();

  @override
  State<_DeadlineCalendarCard> createState() => _DeadlineCalendarCardState();
}

class _DeadlineCalendarCardState extends State<_DeadlineCalendarCard> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
  }

  static Color _colorFor(TrafficStatus status) => switch (status) {
    TrafficStatus.overdue => DocRadarColors.trafficOverdue,
    TrafficStatus.critical => DocRadarColors.trafficCritical,
    TrafficStatus.warning => DocRadarColors.trafficWarning,
    TrafficStatus.inProgress => DocRadarColors.trafficInProgress,
    TrafficStatus.ok => DocRadarColors.trafficOk,
    TrafficStatus.done ||
    TrafficStatus.archived => DocRadarColors.trafficNeutral,
  };

  void _shift(int delta) {
    setState(() => _month = DeadlineCalendar.monthShift(_month, delta));
  }

  void _showDay(BuildContext context, DeadlineCalendarDay day) {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${formatDateLongRu(day.date)} · ${day.docs.length} ${pluralRu(day.docs.length, 'срок', 'срока', 'сроков')}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final v in day.docs)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.circle,
                          size: 14,
                          color: _colorFor(v.status),
                        ),
                        title: Text(
                          v.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${v.docTypeRu} · ${v.status.labelRu}${v.ownerLabel == '—' ? '' : ' · ${v.ownerLabel}'}',
                          style: theme.textTheme.labelSmall,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          context.go('/doc/${v.id}');
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final now = controller.repo.today;
    final grid = DeadlineCalendar.buildMonth(controller.visibleViews, _month);
    final monthCount = grid
        .where((d) => d.inMonth && d.hasDeadlines)
        .fold<int>(0, (s, d) => s + d.docs.length);
    return SectionCard(
      title: 'Календарь сроков',
      subtitle:
          '${DeadlineCalendar.monthTitle(_month)} · дедлайнов в месяце: $monthCount. Нажмите на день, чтобы открыть список документов',
      icon: Icons.calendar_month_rounded,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Предыдущий месяц',
            visualDensity: VisualDensity.compact,
            onPressed: () => _shift(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          TextButton(
            onPressed: () =>
                setState(() => _month = DateTime(now.year, now.month, 1)),
            child: const Text('Сегодня'),
          ),
          IconButton(
            tooltip: 'Следующий месяц',
            visualDensity: VisualDensity.compact,
            onPressed: () => _shift(1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final w in const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'])
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: w == 'Сб' || w == 'Вс'
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: grid.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              childAspectRatio: 1.05,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemBuilder: (context, i) {
              final day = grid[i];
              final isToday =
                  day.date.year == now.year &&
                  day.date.month == now.month &&
                  day.date.day == now.day;
              final color = day.worstStatus == null
                  ? theme.colorScheme.primary
                  : _colorFor(day.worstStatus!);
              return Material(
                color: day.inMonth
                    ? (day.hasDeadlines
                          ? color.withValues(alpha: 0.12)
                          : theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.35))
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                  side: isToday
                      ? BorderSide(color: theme.colorScheme.primary, width: 1.6)
                      : BorderSide.none,
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: day.hasDeadlines ? () => _showDay(context, day) : null,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${day.date.day}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: isToday
                              ? FontWeight.w900
                              : FontWeight.w600,
                          color: day.inMonth
                              ? (isToday
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface)
                              : theme.colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.4,
                                ),
                        ),
                      ),
                      if (day.hasDeadlines) ...[
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 2,
                          children: [
                            for (
                              var k = 0;
                              k < (day.docs.length > 3 ? 3 : day.docs.length);
                              k++
                            )
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: const [
              _LegendDot(
                label: 'Просрочено',
                color: DocRadarColors.trafficOverdue,
              ),
              _LegendDot(
                label: 'Критично',
                color: DocRadarColors.trafficCritical,
              ),
              _LegendDot(label: 'Скоро', color: DocRadarColors.trafficWarning),
              _LegendDot(
                label: 'В работе',
                color: DocRadarColors.trafficInProgress,
              ),
              _LegendDot(label: 'В норме', color: DocRadarColors.trafficOk),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.overdue,
    required this.critical,
    required this.warning,
    required this.inbox,
    required this.total,
    required this.onInbox,
  });

  final int overdue;
  final int critical;
  final int warning;
  final int inbox;
  final int total;
  final VoidCallback onInbox;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = dark ? const Color(0xFF0D3B41) : DocRadarColors.petrol;
    final problem = overdue + critical;
    final headline = total == 0
        ? 'Начните с загрузки первого документа'
        : problem == 0
        ? 'Срочных проблем нет — держите руку на пульсе'
        : '$problem ${pluralRu(problem, 'документ требует', 'документа требуют', 'документов требуют')} немедленного внимания';
    final sub = total == 0
        ? 'Перетащите PDF или сканы во «Входящие»: DocRadar распознает реквизиты офлайн и рассчитает срок по календарю РФ.'
        : 'Под контролем $total ${pluralRu(total, 'документ', 'документа', 'документов')} · просрочено $overdue · критично $critical · внимание $warning${inbox > 0 ? ' · во входящих $inbox' : ''}';
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [base, Color.lerp(base, Colors.black, 0.35)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 640;
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Icon(
                            Icons.wifi_off_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '100% локально · без облака',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                headline,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                sub,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white.withValues(alpha: 0.82),
                  height: 1.45,
                ),
              ),
              if (narrow) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: base,
                  ),
                  onPressed: onInbox,
                  icon: const Icon(Icons.inbox_rounded, size: 18),
                  label: const Text('Открыть входящие'),
                ),
              ],
            ],
          );
          final radar = Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
            child: const Icon(
              Icons.radar_rounded,
              size: 46,
              color: Colors.white,
            ),
          );
          if (narrow) return text;
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: base,
                ),
                onPressed: onInbox,
                icon: const Icon(Icons.inbox_rounded, size: 18),
                label: const Text('Открыть входящие'),
              ),
              const SizedBox(width: 12),
              radar,
            ],
          );
        },
      ),
    );
  }
}

class _StatusDonut extends StatelessWidget {
  const _StatusDonut({required this.counts, required this.total});
  final Map<TrafficStatus, int> counts;
  final int total;

  static const _order = [
    TrafficStatus.overdue,
    TrafficStatus.critical,
    TrafficStatus.warning,
    TrafficStatus.inProgress,
    TrafficStatus.ok,
    TrafficStatus.done,
    TrafficStatus.archived,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final present = _order.where((s) => (counts[s] ?? 0) > 0).toList();
    final sum = present.fold<int>(0, (a, s) => a + (counts[s] ?? 0));
    return LayoutBuilder(
      builder: (context, c) {
        final narrow = c.maxWidth < 380;
        final chart = SizedBox(
          width: 172,
          height: 172,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 54,
                  startDegreeOffset: -90,
                  sections: [
                    for (final s in present)
                      PieChartSectionData(
                        value: (counts[s] ?? 0).toDouble(),
                        color: s.color,
                        radius: 26,
                        showTitle: false,
                        cornerRadius: 4,
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$sum',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                    ),
                  ),
                  Text(
                    'документов',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
        final legend = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in present)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: s.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(s.labelRu, style: theme.textTheme.bodySmall),
                    ),
                    Text(
                      '${counts[s]}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 42,
                      child: Text(
                        '${sum == 0 ? 0 : ((counts[s] ?? 0) * 100 / sum).round()}%',
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
        if (narrow)
          return Column(children: [chart, const SizedBox(height: 12), legend]);
        return Row(
          children: [
            chart,
            const SizedBox(width: 18),
            Expanded(child: legend),
          ],
        );
      },
    );
  }
}

class _DeadlineRow extends StatelessWidget {
  const _DeadlineRow({required this.view, required this.onTap});
  final DocumentView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            SoftIcon(
              icon: docTypeIconData(v.doc.docType),
              color: v.status.color,
              size: 38,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''}${(v.doc.ownerName ?? '').trim().isNotEmpty ? ' · ${v.doc.ownerName}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 136,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StatusPill(status: v.status, compact: true),
                  const SizedBox(height: 4),
                  Text(
                    deadlineSummary(v),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = danger ? theme.colorScheme.error : theme.colorScheme.primary;
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        foregroundColor: theme.colorScheme.onSurface,
      ),
      icon: Icon(icon, size: 18, color: color),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SystemStatusCard extends StatelessWidget {
  const _SystemStatusCard({
    required this.lastBackupAt,
    required this.syncFolderSet,
    required this.onSync,
    required this.onSettings,
  });
  final int? lastBackupAt;
  final bool syncFolderSet;
  final VoidCallback onSync;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    return SectionCard(
      title: 'Синхронизация и резервные копии',
      icon: Icons.sync_lock_rounded,
      child: FutureBuilder<List<PairedDevice>>(
        future: controller.pairedDevices(),
        builder: (context, snap) {
          final devices = snap.data ?? const <PairedDevice>[];
          final active = devices.where((d) => d.isRevoked == 0).length;
          final lastSync = devices.fold<int>(
            0,
            (m, d) => (d.lastSyncAt ?? 0) > m ? (d.lastSyncAt ?? 0) : m,
          );
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _MiniStat(
                icon: Icons.devices_rounded,
                label: 'Устройств сопряжено',
                value: snap.connectionState == ConnectionState.waiting
                    ? '…'
                    : '$active',
                color: active > 0
                    ? DocRadarColors.trafficOk
                    : DocRadarColors.trafficNeutral,
              ),
              _MiniStat(
                icon: Icons.sync_rounded,
                label: 'Последняя синхронизация',
                value: lastSync > 0
                    ? formatDateTime(
                        DateTime.fromMillisecondsSinceEpoch(lastSync),
                      )
                    : (syncFolderSet ? 'папка настроена' : 'не выполнялась'),
                color: lastSync > 0 || syncFolderSet
                    ? Theme.of(context).colorScheme.primary
                    : DocRadarColors.trafficNeutral,
              ),
              _MiniStat(
                icon: Icons.backup_outlined,
                label: 'Последняя копия',
                value: lastBackupAt != null && lastBackupAt! > 0
                    ? formatDateTime(
                        DateTime.fromMillisecondsSinceEpoch(lastBackupAt!),
                      )
                    : 'не создавалась',
                color: lastBackupAt != null && lastBackupAt! > 0
                    ? DocRadarColors.trafficOk
                    : DocRadarColors.trafficWarning,
              ),
              OutlinedButton.icon(
                onPressed: onSync,
                icon: const Icon(Icons.lan_outlined, size: 17),
                label: const Text('Синхронизация'),
              ),
              OutlinedButton.icon(
                onPressed: onSettings,
                icon: const Icon(
                  Icons.settings_backup_restore_rounded,
                  size: 17,
                ),
                label: const Text('Копии'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LockedWorkspacesCard extends StatelessWidget {
  const _LockedWorkspacesCard({required this.workspaces});
  final List<Workspace> workspaces;

  Future<void> _unlock(BuildContext context, Workspace w) async {
    final controller = AppScope.read(context);
    if (!controller.hasWorkspacePin(w.id)) {
      final err = await controller.unlockPrivateWorkspace(w.id);
      if (err != null && context.mounted) showSnack(context, err, error: true);
      return;
    }
    final ctrl = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Открыть «${w.name}»'),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'PIN-код пространства',
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Открыть'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (pin == null || !context.mounted) return;
    final err = await controller.unlockPrivateWorkspace(w.id, pin: pin);
    if (err != null && context.mounted) showSnack(context, err, error: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    if (workspaces.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: primary.withValues(alpha: 0.3)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_rounded, size: 18, color: primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Приватные пространства',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
          for (final w in workspaces)
            OutlinedButton.icon(
              onPressed: () => _unlock(context, w),
              icon: const Icon(Icons.lock_open_rounded, size: 16),
              label: Text(w.name),
            ),
          Text(
            'скрыты до разблокировки',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AttentionCard extends StatelessWidget {
  const _AttentionCard({
    required this.views,
    required this.today,
    required this.custodyOverdue,
    required this.letters,
    required this.submissionWindow,
    required this.next14,
  });

  final List<DocumentView> views;
  final DateTime today;
  final List<DocumentView> custodyOverdue;
  final List<DocumentView> letters;
  final List<DocumentView> submissionWindow;
  final List<DocumentView> next14;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total =
        custodyOverdue.length +
        letters.length +
        submissionWindow.length +
        next14.length;
    if (total == 0) {
      return SectionCard(
        title: 'Требует внимания',
        subtitle:
            'Ближайшие 14 дней, письма без ответа, невозвращённые оригиналы',
        icon: Icons.notifications_active_outlined,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.check_circle_outline_rounded,
                size: 20,
                color: DocRadarColors.trafficOk,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Сейчас ничего срочного нет.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    Widget tile({
      required IconData icon,
      required Color color,
      required String label,
      required DocumentView v,
      String? trailing,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.go('/doc/${v.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  v.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                trailing ?? label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    String deadlineTime(DocumentView v) {
      final d = v.effectiveDueDate;
      if (d == null) return '';
      final days = calendarDaysBetween(today, d);
      return days == 0 ? 'сегодня' : (days == 1 ? 'завтра' : 'через $days дн.');
    }

    return SectionCard(
      title: 'Требует внимания',
      subtitle: 'Ближайшие 14 дней, письма без ответа, невозвращённые оригиналы и окна подачи',
      icon: Icons.notifications_active_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final v in custodyOverdue.take(4))
            tile(
              icon: Icons.assignment_return_outlined,
              color: DocRadarColors.trafficOverdue,
              label: 'оригинал не возвращён',
              v: v,
            ),
          for (final v in submissionWindow.take(4))
            tile(
              icon: Icons.outbox_outlined,
              color: DocRadarColors.trafficWarning,
              label:
                  'подать не позднее ${v.traffic.submitByDate == null ? '' : formatDate(v.traffic.submitByDate!)}',
              v: v,
            ),
          for (final v in letters.take(4))
            tile(
              icon: Icons.mail_outline_rounded,
              color: DocRadarColors.trafficWarning,
              label: 'письмо без ответа',
              v: v,
            ),
          for (final v in next14.take(8))
            tile(
              icon: Icons.event_rounded,
              color: v.status.color,
              label: deadlineTime(v),
              v: v,
            ),
        ],
      ),
    );
  }
}

class _HorizonCard extends StatefulWidget {
  const _HorizonCard();

  @override
  State<_HorizonCard> createState() => _HorizonCardState();
}

class _HorizonCardState extends State<_HorizonCard> {
  int _months = 6;

  static const _monthShort = [
    'янв',
    'фев',
    'мар',
    'апр',
    'май',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final views = controller.activeViews
        .where(
          (v) =>
              v.status != TrafficStatus.archived &&
              v.status != TrafficStatus.done,
        )
        .toList();
    final now = controller.repo.today;
    final buckets = List.generate(_months, (i) {
      final m = DateTime(now.year, now.month + i, 1);
      return (month: m, count: 0, costs: <String, double>{});
    });
    for (final v in views) {
      final d = v.effectiveDueDate;
      if (d == null) continue;
      final idx = (d.year - now.year) * 12 + (d.month - now.month);
      if (idx < 0 || idx >= _months) continue;
      final costs = Map<String, double>.of(buckets[idx].costs);
      final cost = v.effectiveCost ?? 0;
      if (cost != 0) {
        final code = v.effectiveCurrency;
        costs[code] = (costs[code] ?? 0) + cost;
      }
      buckets[idx] = (
        month: buckets[idx].month,
        count: buckets[idx].count + 1,
        costs: costs,
      );
    }
    final maxCount = buckets.fold<int>(0, (m, b) => b.count > m ? b.count : m);
    final totalCount = buckets.fold<int>(0, (m, b) => m + b.count);
    final totalCosts = <String, double>{};
    for (final b in buckets) {
      for (final entry in b.costs.entries) {
        totalCosts[entry.key] = (totalCosts[entry.key] ?? 0) + entry.value;
      }
    }
    final primary = theme.colorScheme.primary;
    return SectionCard(
      title: 'Горизонт сроков и бюджета',
      subtitle:
          'Документы со сроком в ближайшие $_months мес. · $totalCount шт. · ${formatCurrencyTotals(totalCosts)}',
      icon: Icons.bar_chart_rounded,
      trailing: SegmentedButton<int>(
        showSelectedIcon: false,
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        segments: const [
          ButtonSegment(value: 3, label: Text('3 мес.')),
          ButtonSegment(value: 6, label: Text('6 мес.')),
          ButtonSegment(value: 12, label: Text('12 мес.')),
        ],
        selected: {_months},
        onSelectionChanged: (s) => setState(() => _months = s.first),
      ),
      child: totalCount == 0
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'В этом горизонте нет документов со сроком.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 170,
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: (maxCount == 0 ? 1 : maxCount) * 1.2,
                      barTouchData: BarTouchData(enabled: false),
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            getTitlesWidget: (value, meta) {
                              final i = value.toInt();
                              if (i < 0 || i >= buckets.length)
                                return const SizedBox.shrink();
                              final m = buckets[i].month;
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${_monthShort[m.month - 1]}${_months > 6 && m.month == 1 ? '\n${m.year}' : ''}',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontSize: 10,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < buckets.length; i++)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: buckets[i].count.toDouble(),
                                width: _months > 6 ? 10 : 18,
                                color: i == 0
                                    ? DocRadarColors.trafficOverdue
                                    : primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (totalCosts.values.any((v) => v > 0))
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final b in buckets)
                        for (final entry in b.costs.entries)
                          if (entry.value > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${_monthShort[b.month.month - 1]}: ${formatMoneyFor(entry.value, entry.key)}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                ),
                              ),
                            ),
                    ],
                  ),
              ],
            ),
    );
  }
}

class _PinnedDossiersCard extends StatelessWidget {
  const _PinnedDossiersCard({required this.dossiers});
  final List<Dossier> dossiers;

  @override
  Widget build(BuildContext context) {
    if (dossiers.isEmpty) return const SizedBox.shrink();
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    return SectionCard(
      title: 'Закреплённые досье',
      subtitle: 'Комплектность обязательных документов',
      icon: Icons.rule_folder_outlined,
      trailing: TextButton(
        onPressed: () => context.go('/dossiers'),
        child: const Text('Все досье'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in dossiers)
            FutureBuilder<DossierMatrix>(
              future: controller.repo.computeDossierMatrix(
                d.id,
                allViews: controller.visibleViews,
              ),
              builder: (context, snap) {
                final m = snap.data;
                final requiredTotal = m?.requiredTotal ?? 0;
                final requiredPresent = m?.requiredPresent ?? 0;
                final ratio = requiredTotal == 0
                    ? (m != null ? 1.0 : 0.0)
                    : requiredPresent / requiredTotal;
                final complete = m?.isComplete ?? false;
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => context.go('/dossiers?open=${d.id}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        SoftIcon(
                          icon: Icons.folder_special_outlined,
                          color: complete
                              ? DocRadarColors.trafficOk
                              : DocRadarColors.trafficWarning,
                          size: 36,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: ratio.clamp(0.0, 1.0),
                                  minHeight: 6,
                                  color: complete
                                      ? DocRadarColors.trafficOk
                                      : DocRadarColors.trafficWarning,
                                  backgroundColor:
                                      theme.colorScheme.surfaceContainerHigh,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          m == null ? '…' : '$requiredPresent / $requiredTotal',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: complete
                                ? DocRadarColors.trafficOk
                                : DocRadarColors.trafficWarning,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({
    required this.overdue,
    required this.critical,
    required this.text,
    required this.onView,
  });
  final int overdue;
  final int critical;
  final String text;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = overdue > 0
        ? DocRadarColors.trafficOverdue
        : DocRadarColors.trafficCritical;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.notifications_active_rounded, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
            ),
            onPressed: onView,
            child: const Text('Показать'),
          ),
        ],
      ),
    );
  }
}

class _UpcomingExpensesCard extends StatefulWidget {
  const _UpcomingExpensesCard();

  @override
  State<_UpcomingExpensesCard> createState() => _UpcomingExpensesCardState();
}

class _UpcomingExpensesCardState extends State<_UpcomingExpensesCard> {
  int _windowIndex = 0;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final windows = controller.financialWindows;
    if (windows.isEmpty) return const SizedBox.shrink();
    final index = _windowIndex.clamp(0, windows.length - 1);
    final window = windows[index];
    final hasAny = windows.any((w) => w.items.isNotEmpty);
    return SectionCard(
      title: 'Предстоящие расходы',
      subtitle: 'Финансовый календарь продлений: суммы по документам со сроками в выбранном окне, раздельно по валютам',
      icon: Icons.payments_outlined,
      trailing: OutlinedButton.icon(
        onPressed: () => context.go('/registry?costWindow=${window.days}'),
        icon: const Icon(Icons.open_in_new_rounded, size: 16),
        label: const Text('В реестр'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < windows.length; i++)
                ChoiceChip(
                  label: Text(windows[i].label),
                  selected: i == index,
                  onSelected: (_) => setState(() => _windowIndex = i),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!hasAny)
            Text(
              'У документов пока не заполнена стоимость или сроки вне горизонта 12 месяцев.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Итого за ${window.label}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        window.totals.isEmpty
                            ? '—'
                            : FinancialCalendar.formatTotals(window.totals),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${window.items.length} док.',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (window.items.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final item in window.items.take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatDate(item.dueDate),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        formatMoneyFor(item.amount, item.currency),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              if (window.items.length > 5)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '… и ещё ${window.items.length - 5}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ] else
              Text(
                'В этом окне расходов нет.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _DataHealthCard extends StatelessWidget {
  const _DataHealthCard({
    super.key,
    required this.views,
    required this.calendarMaxYear,
  });

  final List<DocumentView> views;
  final int calendarMaxYear;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final active = views.where((v) => v.doc.isDeleted == 0).toList();
    final noFolder = active.where((v) => v.doc.folderId == null).length;
    final noDue = active
        .where((v) => v.doc.dueDate == null && v.status.isActive)
        .length;
    final weakOcr = active
        .where(
          (v) =>
              v.attachments.isNotEmpty &&
              v.attachments.every(
                (a) =>
                    a.ocrTextGz == null ||
                    a.ocrTextGz!.isEmpty ||
                    (a.ocrQualityScore != null && a.ocrQualityScore! < 0.35),
              ),
        )
        .length;
    final noFiles = active.where((v) => v.attachments.isEmpty).length;
    final expiredRetention = active
        .where(
          (v) =>
              v.doc.retentionUntil != null &&
              DateTime.fromMillisecondsSinceEpoch(
                v.doc.retentionUntil!,
              ).isBefore(now),
        )
        .length;
    final maxDocYear = active
        .map((v) => v.effectiveDueDate?.year ?? 0)
        .fold<int>(0, (a, b) => a > b ? a : b);
    final calendarOutdated =
        calendarMaxYear > 0 && maxDocYear > calendarMaxYear;

    Widget chip(String label, int count, Color color, VoidCallback onTap) =>
        ActionChip(
          avatar: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.16),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          label: Text(label),
          onPressed: onTap,
        );

    return SectionCard(
      title: 'Здоровье базы',
      subtitle: 'Быстрый контроль незаполненных карточек, OCR, вложений и сроков хранения',
      icon: Icons.health_and_safety_outlined,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          chip(
            'Без папки',
            noFolder,
            noFolder > 0 ? DocRadarColors.trafficWarning : DocRadarColors.trafficOk,
            () => context.go('/archive'),
          ),
          chip(
            'Без срока',
            noDue,
            noDue > 0 ? DocRadarColors.trafficInProgress : DocRadarColors.trafficOk,
            () => context.go('/registry'),
          ),
          chip(
            'Слабый/пустой OCR',
            weakOcr,
            weakOcr > 0 ? DocRadarColors.trafficCritical : DocRadarColors.trafficOk,
            () => context.go('/registry'),
          ),
          chip(
            'Без вложений',
            noFiles,
            noFiles > 0 ? DocRadarColors.trafficWarning : DocRadarColors.trafficOk,
            () => context.go('/registry'),
          ),
          chip(
            'Истёк срок хранения',
            expiredRetention,
            expiredRetention > 0
                ? DocRadarColors.trafficOverdue
                : DocRadarColors.trafficOk,
            () => context.go('/archive'),
          ),
          if (calendarOutdated)
            ActionChip(
              avatar: const Icon(
                Icons.calendar_month_outlined,
                size: 16,
                color: DocRadarColors.trafficOverdue,
              ),
              label: Text(
                'Есть сроки после $calendarMaxYear г. — обновите календарь',
              ),
              onPressed: () => context.go('/settings'),
            ),
        ],
      ),
    );
  }
}
