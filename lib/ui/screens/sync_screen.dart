import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/dr_date.dart';
import '../../services/sync/sync_client.dart';
import '../widgets/common.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  List<PairedDevice> _devices = const [];
  List<SyncConflictRow> _conflicts = const [];
  int _pending = 0;
  bool _loading = true;
  bool _working = false;
  String? _message;
  String? _lastRunSummary;
  bool _showAllConflicts = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // ignore: discarded_futures
    _reload();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final controller = AppScope.read(context);
    try {
      final devices = await controller.pairedDevices();
      final conflicts = await controller.recentConflicts();
      final pending = await controller.pendingChangelogCount();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _conflicts = conflicts;
        _pending = pending;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startServer() async {
    final controller = AppScope.read(context);
    setState(() {
      _working = true;
      _message = null;
    });
    final err = await controller.startSyncServer();
    if (!mounted) return;
    setState(() {
      _working = false;
      _message = err ?? 'Сервер синхронизации запущен на этом устройстве.';
    });
    await _reload();
  }

  Future<void> _stopServer() async {
    final controller = AppScope.read(context);
    await controller.stopSyncServer();
    if (mounted) setState(() => _message = 'Сервер синхронизации остановлен.');
    await _reload();
  }

  Future<void> _newPairing() async {
    final controller = AppScope.read(context);
    setState(() {
      _working = true;
      _message = null;
    });
    final session = await controller.createPairing();
    if (!mounted) return;
    setState(() {
      _working = false;
      if (session == null) _message = controller.errorMessage ?? 'Не удалось создать код сопряжения.';
    });
  }

  Future<void> _syncNow(PairedDevice device) async {
    final controller = AppScope.read(context);
    setState(() => _lastRunSummary = null);
    final result = await controller.syncWithDevice(device);
    if (!mounted) return;
    if (result == null) {
      setState(() => _message = controller.errorMessage ?? 'Синхронизация не удалась.');
    } else {
      setState(() {
        _message = null;
        _lastRunSummary = _describeRun(result);
      });
    }
    await _reload();
  }

  String _describeRun(SyncRunResult r) {
    final parts = <String>[
      'отправлено изменений: ${r.pushedEntries}',
      'получено: ${r.pulledEntries}',
      'применено: ${r.appliedEntries}',
      if (r.blobsUploaded > 0) 'файлов отправлено: ${r.blobsUploaded}',
      if (r.blobsDownloaded > 0) 'файлов получено: ${r.blobsDownloaded}',
      if (r.blobsFailed > 0) 'ошибок файлов: ${r.blobsFailed}',
      if (r.conflicts > 0) 'конфликтов: ${r.conflicts}',
    ];
    final warning = (r.warning ?? '').trim();
    return 'Синхронизация завершена: ${parts.join(' · ')}${warning.isEmpty ? '' : ' · $warning'}';
  }

  Future<void> _toggleLive(bool enable) async {
    final controller = AppScope.read(context);
    await controller.updateSettings((s) {}, reschedule: false);
    if (enable) {
      await controller.connectLiveSync();
      if (!mounted) return;
      setState(() => _message = controller.liveConnected ? 'Живая синхронизация подключена.' : 'Нет доступного устройства для живой синхронизации. Проверьте адрес и запущенный сервер.');
    } else {
      await controller.disconnectLiveSync();
      if (!mounted) return;
      setState(() => _message = 'Живая синхронизация отключена.');
    }
  }

  Future<void> _revoke(PairedDevice device, bool revoke) async {
    final controller = AppScope.read(context);
    if (!revoke) {
      final ok = await confirmAction(
        context,
        title: 'Восстановить доступ устройства?',
        message: 'Устройство «${device.deviceName}» снова сможет синхронизироваться с этим хранилищем.',
        confirmLabel: 'Восстановить',
        destructive: true,
      );
      if (!ok || !mounted) return;
    } else {
      final ok = await confirmAction(
        context,
        title: 'Отозвать устройство?',
        message: 'Устройство «${device.deviceName}» потеряет доступ к хранилищу. Его ключ сопряжения будет отклоняться сервером.',
        confirmLabel: 'Отозвать',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await controller.revokeDevice(device.deviceId, !revoke);
    await _reload();
  }

  Future<void> _removeDevice(PairedDevice device) async {
    final controller = AppScope.read(context);
    final ok = await confirmAction(
      context,
      title: 'Удалить устройство?',
      message: 'Запись о сопряжении с «${device.deviceName}» будет удалена. Для повторной синхронизации потребуется новое сопряжение по QR-коду.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await controller.removePairedDevice(device.deviceId);
    await _reload();
  }

  Future<void> _editAddress(PairedDevice device) async {
    final controller = AppScope.read(context);
    final result = await showDialog<({String host, int port})>(
      context: context,
      builder: (_) => _AddressDialog(device: device),
    );
    if (result == null || !mounted) return;
    await controller.updatePairedDeviceAddress(device, host: result.host, port: result.port);
    await _reload();
    if (mounted) setState(() => _message = 'Адрес устройства сохранён.');
  }

  Future<void> _resolve(SyncConflictRow conflict, {required bool useRemote}) async {
    final controller = AppScope.read(context);
    try {
      await controller.resolveConflict(conflict, useRemote: useRemote);
      if (mounted) setState(() => _message = 'Конфликт отмечен как решённый.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Не удалось решить конфликт: $e');
    }
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final serverRunning = controller.syncServer?.isRunning == true;
    final actualPort = controller.syncServer?.actualPort;
    final session = controller.pairingSession;
    final sessionActive = session != null && !session.isExpired;
    final conflicts = _conflicts.where((c) => !c.isResolved).toList();
    final conflictTotal = _conflicts.length;
    final visibleConflicts = _showAllConflicts ? conflicts : conflicts.take(5).toList();
    final busy = _working || controller.syncing;
    final hasAddressable = _devices.any((d) => d.isRevoked == 0 && (d.lastKnownIp ?? '').isNotEmpty && (d.lastKnownPort ?? 0) > 0);

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 940;
      final pad = wide ? 28.0 : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeader(
                    title: 'Синхронизация Windows ↔ Android',
                    subtitle: 'Прямой обмен по локальной сети без облака: изменения передаются в зашифрованном виде, файлы — уже зашифрованными блоками',
                  ),
                  const SizedBox(height: 14),
                  _StatusBanner(
                    serverRunning: serverRunning,
                    liveConnected: controller.liveConnected,
                    pending: _pending,
                    deviceCount: _devices.length,
                    syncing: controller.syncing,
                    progress: controller.syncProgress,
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 10),
                    _MessageBar(text: _message!, isError: _message!.toLowerCase().contains('не удал') || _message!.toLowerCase().contains('нет доступного') || _message!.toLowerCase().contains('ошиб') || _message!.toLowerCase().contains('запуск') && _message!.toLowerCase().contains('не')),
                  ],
                  if (_lastRunSummary != null) ...[
                    const SizedBox(height: 10),
                    _MessageBar(text: _lastRunSummary!, isError: false),
                  ],
                  const SizedBox(height: 16),
                  AdaptiveTwoPane(
                    breakpoint: 1000,
                    leftFlex: 5,
                    rightFlex: 6,
                    left: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionCard(
                          title: 'Это устройство как сервер',
                          subtitle: serverRunning ? 'Принимает сопряжённые устройства в локальной сети' : 'Запустите сервер, чтобы принимать другие устройства',
                          icon: Icons.dns_outlined,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                SoftIcon(icon: serverRunning ? Icons.wifi_tethering_rounded : Icons.wifi_tethering_off_rounded, color: serverRunning ? DocRadarColors.trafficOk : DocRadarColors.trafficNeutral, size: 40),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(serverRunning ? 'Сервер работает' : 'Сервер остановлен', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 2),
                                    Text(
                                      serverRunning
                                          ? 'Порт ${actualPort ?? controller.settings.syncPort} · имя хоста: ${controller.device.name} · устройств в сети: ${_devices.where((d) => d.isRevoked == 0).length}'
                                          : 'Настройки порта: ${controller.settings.syncPort} (изменяются в разделе «Настройки»). windows-брандмауэр может запросить разрешение для приложения.',
                                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                                    ),
                                  ]),
                                ),
                              ]),
                              const SizedBox(height: 12),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                if (!serverRunning)
                                  FilledButton.icon(
                                    onPressed: busy ? null : _startServer,
                                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                    label: const Text('Запустить сервер'),
                                  )
                                else ...[
                                  OutlinedButton.icon(
                                    onPressed: busy ? null : _stopServer,
                                    icon: const Icon(Icons.stop_rounded, size: 18),
                                    label: const Text('Остановить'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: busy ? null : _newPairing,
                                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                                    label: Text(sessionActive ? 'Новый QR-код' : 'Сопрячь устройство по QR'),
                                  ),
                                ],
                              ]),
                              const SizedBox(height: 10),
                              Text(
                                'Сопряжение: на Android-устройстве откройте DocRadar → «Присоединиться к хранилищу» → сканирование QR и введите пароль хранилища. Код действует 5 минут. Обмен идёт только по локальной сети.',
                                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (sessionActive)
                          SectionCard(
                            title: 'Код сопряжения',
                            subtitle: 'Отсканируйте QR-код на Android-устройстве в том же Wi-Fi',
                            icon: Icons.qr_code_rounded,
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(color: DocRadarColors.trafficWarning.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                              child: Text('действует ${_remaining(session.expiresAt)}', style: theme.textTheme.labelSmall?.copyWith(color: DocRadarColors.trafficWarning, fontWeight: FontWeight.w800)),
                            ),
                            child: Center(
                              child: Column(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                                    child: QrImageView(
                                      data: session.uri,
                                      version: QrVersions.auto,
                                      size: 236,
                                      backgroundColor: Colors.white,
                                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                                      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Text('Код: ', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                                    SelectableText(session.code, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 2)),
                                  ]),
                                  const SizedBox(height: 4),
                                  Text('Адрес сервера: ${session.host}:${session.port}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                                  const SizedBox(height: 8),
                                  Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                                    OutlinedButton.icon(
                                      onPressed: () async {
                                        await Clipboard.setData(ClipboardData(text: session.uri));
                                        if (context.mounted) showSnack(context, 'Ссылка сопряжения скопирована в буфер обмена.');
                                      },
                                      icon: const Icon(Icons.copy_rounded, size: 16),
                                      label: const Text('Копировать ссылку'),
                                    ),
                                  ]),
                                ],
                              ),
                            ),
                          )
                        else if (session != null)
                          SectionCard(
                            title: 'Код сопряжения истёк',
                            subtitle: 'Создайте новый QR-код — он действует 5 минут',
                            icon: Icons.timer_off_outlined,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton.tonalIcon(onPressed: busy ? null : _newPairing, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Создать новый QR-код')),
                            ),
                          ),
                        const SizedBox(height: 14),
                        SectionCard(
                          title: 'Живая синхронизация',
                          subtitle: 'Автоматически подтягивать изменения, пока сервер доступен',
                          icon: Icons.swap_horiz_rounded,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                value: controller.liveConnected,
                                onChanged: busy || !hasAddressable ? null : _toggleLive,
                                title: const Text('Подключить живую синхронизацию'),
                                subtitle: Text(
                                  !hasAddressable
                                      ? 'Нет устройства с известным адресом. Выполните сопряжение или укажите адрес вручную.'
                                      : (controller.liveConnected ? 'Подключено: изменения синхронизируются автоматически' : 'Использует первое активное устройство с известным адресом'),
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                              if (controller.syncing && controller.syncProgress != null) ...[
                                const SizedBox(height: 6),
                                ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: controller.syncProgress!.fraction, minHeight: 7)),
                                const SizedBox(height: 6),
                                Text('${controller.syncProgress!.stage} · ${(controller.syncProgress!.fraction * 100).round()}%', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    right: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionCard(
                          title: 'Сопряжённые устройства · ${_devices.length}',
                          subtitle: 'Каждое устройство имеет свой ключ; отозванные не могут обмениваться данными',
                          icon: Icons.devices_rounded,
                          trailing: IconButton(tooltip: 'Обновить список', onPressed: busy ? null : _reload, icon: const Icon(Icons.refresh_rounded, size: 20)),
                          child: _loading
                              ? const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator()))
                              : _devices.isEmpty
                                  ? const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 14),
                                      child: EmptyState(
                                        icon: Icons.devices_other_rounded,
                                        title: 'Сопряжённых устройств пока нет',
                                        message: 'Запустите сервер и покажите QR-код на Android-устройстве, либо присоединитесь к хранилищу на другом устройстве с помощью его кода.',
                                      ),
                                    )
                                  : Column(
                                      children: [
                                        for (var i = 0; i < _devices.length; i++) ...[
                                          _DeviceTile(
                                            device: _devices[i],
                                            syncing: controller.syncing,
                                            onSync: () => _syncNow(_devices[i]),
                                            onRevoke: () => _revoke(_devices[i], _devices[i].isRevoked == 0),
                                            onRemove: () => _removeDevice(_devices[i]),
                                            onEditAddress: () => _editAddress(_devices[i]),
                                          ),
                                          if (i < _devices.length - 1) const Divider(height: 1),
                                        ],
                                      ],
                                    ),
                        ),
                        const SizedBox(height: 14),
                        SectionCard(
                          title: 'Конфликты синхронизации${conflicts.isEmpty ? '' : ' · открытых: ${conflicts.length}'}',
                          subtitle: 'Поля, изменённые на двух устройствах одновременно. Правило: побеждает более поздняя отметка HLC; при равенстве — большее значение',
                          icon: Icons.call_split_rounded,
                          trailing: conflictTotal > 0
                              ? TextButton(onPressed: () => setState(() => _showAllConflicts = !_showAllConflicts), child: Text(_showAllConflicts ? 'Свернуть' : 'Показать все ($conflictTotal)'))
                              : null,
                          child: _loading
                              ? const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator()))
                              : conflicts.isEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      child: EmptyState(
                                        icon: Icons.verified_outlined,
                                        title: conflictTotal == 0 ? 'Конфликтов нет' : 'Все конфликты решены',
                                        message: conflictTotal == 0 ? 'Если два устройства изменят одно и то же поле до синхронизации, запись появится здесь — вы сможете выбрать локальное или удалённое значение.' : 'Открытых конфликтов не осталось. Решённые записи остаются в журнале.',
                                      ),
                                    )
                                  : Column(
                                      children: [
                                        for (final c in visibleConflicts) _ConflictTile(conflict: c, onResolve: (useRemote) => _resolve(c, useRemote: useRemote)),
                                        if (!_showAllConflicts && conflicts.length > visibleConflicts.length)
                                          Padding(padding: const EdgeInsets.only(top: 6), child: Text('Показаны первые 5 из ${conflicts.length} открытых.', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
                                      ],
                                    ),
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
    });
  }

  String _remaining(DateTime expiresAt) {
    final left = expiresAt.difference(DateTime.now());
    if (left.isNegative) return '0:00';
    final m = left.inMinutes;
    final s = left.inSeconds % 60;
    return '$m:${twoDigits(s)}';
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.serverRunning, required this.liveConnected, required this.pending, required this.deviceCount, required this.syncing, required this.progress});

  final bool serverRunning;
  final bool liveConnected;
  final int pending;
  final int deviceCount;
  final bool syncing;
  final SyncProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = syncing ? DocRadarColors.trafficInProgress : (serverRunning || liveConnected ? DocRadarColors.petrol : DocRadarColors.trafficNeutral);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            SoftIcon(icon: syncing ? Icons.sync_rounded : (serverRunning ? Icons.wifi_tethering_rounded : Icons.sync_problem_rounded), color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(spacing: 14, runSpacing: 4, children: [
                _BannerFact(label: 'Сервер', value: serverRunning ? 'запущен' : 'остановлен', color: serverRunning ? DocRadarColors.trafficOk : DocRadarColors.trafficNeutral),
                _BannerFact(label: 'Живая связь', value: liveConnected ? 'подключена' : 'нет', color: liveConnected ? DocRadarColors.trafficOk : DocRadarColors.trafficNeutral),
                _BannerFact(label: 'Устройств', value: '$deviceCount', color: DocRadarColors.petrol),
                _BannerFact(label: 'Изменений в журнале', value: '$pending', color: pending > 0 ? DocRadarColors.trafficWarning : DocRadarColors.trafficOk),
              ]),
            ),
          ]),
          if (syncing && progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: progress!.fraction, minHeight: 7)),
            const SizedBox(height: 5),
            Text('Синхронизация: ${progress!.stage} · ${(progress!.fraction * 100).round()}%', style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}

class _BannerFact extends StatelessWidget {
  const _BannerFact({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text('$label: ', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
        child: Text(value, style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800)),
      ),
    ]);
  }
}

class _MessageBar extends StatelessWidget {
  const _MessageBar({required this.text, required this.isError});
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError ? DocRadarColors.trafficOverdue : DocRadarColors.trafficOk;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600, height: 1.35))),
      ]),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device, required this.syncing, required this.onSync, required this.onRevoke, required this.onRemove, required this.onEditAddress});

  final PairedDevice device;
  final bool syncing;
  final VoidCallback onSync;
  final VoidCallback onRevoke;
  final VoidCallback onRemove;
  final VoidCallback onEditAddress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final revoked = device.isRevoked != 0;
    final host = (device.lastKnownIp ?? '').trim();
    final port = device.lastKnownPort ?? 0;
    final hasAddress = host.isNotEmpty && port > 0;
    final lastSync = device.lastSyncAt == null ? null : DateTime.fromMillisecondsSinceEpoch(device.lastSyncAt!);
    final platformIcon = device.platform.toLowerCase().contains('android') ? Icons.android_rounded : (device.platform.toLowerCase().contains('win') ? Icons.desktop_windows_rounded : Icons.devices_other_rounded);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SoftIcon(icon: platformIcon, color: revoked ? DocRadarColors.trafficNeutral : (hasAddress ? DocRadarColors.petrol : DocRadarColors.trafficWarning), size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(device.deviceName, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5, decoration: revoked ? TextDecoration.lineThrough : null, color: revoked ? theme.colorScheme.onSurfaceVariant : null)),
                  if (revoked)
                    _Tag(label: 'отозвано', color: DocRadarColors.trafficOverdue)
                  else if (hasAddress)
                    _Tag(label: 'готово к обмену', color: DocRadarColors.trafficOk)
                  else
                    _Tag(label: 'нужен адрес', color: DocRadarColors.trafficWarning),
                ]),
                const SizedBox(height: 3),
                Text(
                  '${device.platform}${hasAddress ? ' · $host:$port' : ' · адрес неизвестен'}',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                Text(
                  lastSync == null ? 'Ещё не синхронизировалось' : 'Последняя синхронизация: ${formatDate(lastSync)} ${twoDigits(lastSync.hour)}:${twoDigits(lastSync.minute)}',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 3),
                Text('Отпечаток ключа: ${shortText(device.certFingerprintSha256, max: 24)}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontFamily: 'monospace', fontSize: 10.5)),
              ]),
            ),
            PopupMenuButton<String>(
              tooltip: 'Действия с устройством',
              onSelected: (v) {
                switch (v) {
                  case 'sync':
                    onSync();
                  case 'address':
                    onEditAddress();
                  case 'revoke':
                    onRevoke();
                  case 'remove':
                    onRemove();
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(value: 'sync', enabled: !revoked && hasAddress && !syncing, child: const ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.sync_rounded, size: 18), title: Text('Синхронизировать сейчас'))),
                const PopupMenuItem(value: 'address', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_location_alt_outlined, size: 18), title: Text('Указать адрес вручную'))),
                PopupMenuItem(value: 'revoke', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(revoked ? Icons.lock_open_rounded : Icons.block_rounded, size: 18), title: Text(revoked ? 'Восстановить доступ' : 'Отозвать устройство'))),
                PopupMenuItem(value: 'remove', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_outline_rounded, size: 18, color: theme.colorScheme.error), title: Text('Удалить запись', style: TextStyle(color: theme.colorScheme.error)))),
              ],
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: revoked || !hasAddress || syncing ? null : onSync,
                icon: syncing ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded, size: 17),
                label: Text(syncing ? 'Синхронизация…' : 'Синхронизировать'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onEditAddress,
              icon: const Icon(Icons.edit_location_alt_outlined, size: 17),
              label: const Text('Адрес'),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800)),
    );
  }
}

class _ConflictTile extends StatelessWidget {
  const _ConflictTile({required this.conflict, required this.onResolve});
  final SyncConflictRow conflict;
  final void Function(bool useRemote) onResolve;

  String _fmt(Object? v) {
    if (v == null) return '—';
    final s = v is String ? v : v.toString();
    return s.length > 160 ? '${s.substring(0, 160)}…' : s;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entityLabel = switch (conflict.entityType) {
      'document' => 'Документ',
      'action_item' => 'Пункт предписания',
      'attachment' => 'Вложение',
      'workspace' => 'Рабочая область',
      'tag' => 'Тег',
      'dossier' => 'Досье',
      'dossier_req' => 'Требование досье',
      'link' => 'Связь',
      _ => conflict.entityType,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.warning_amber_rounded, size: 18, color: DocRadarColors.trafficWarning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$entityLabel${conflict.fieldName == '*' || conflict.fieldName.isEmpty ? '' : ' · поле «${conflict.fieldName}»'}',
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ),
          Text(
            '${conflict.remoteDeviceName.isEmpty ? 'другое устройство' : conflict.remoteDeviceName} · ${formatDate(DateTime.fromMillisecondsSinceEpoch(conflict.createdAt))}',
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _valueLine(context, 'Локальное значение', _fmt(conflict.localValue), DocRadarColors.petrol),
            const SizedBox(height: 6),
            _valueLine(context, 'Удалённое значение', _fmt(conflict.remoteValue), DocRadarColors.trafficWarning),
          ]),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          OutlinedButton.icon(
            onPressed: () => onResolve(false),
            icon: const Icon(Icons.computer_rounded, size: 16),
            label: const Text('Оставить локальное'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => onResolve(true),
            icon: const Icon(Icons.cloud_download_outlined, size: 16),
            label: const Text('Принять удалённое'),
          ),
        ]),
        const SizedBox(height: 4),
        Text('Сущность: ${shortText(conflict.entityId, max: 18)}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 10.5)),
      ]),
    );
  }

  Widget _valueLine(BuildContext context, String label, String value, Color color) {
    final theme = Theme.of(context);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 3, height: 16, margin: const EdgeInsets.only(top: 2), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 8),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800)),
          SelectableText(value, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
        ]),
      ),
    ]);
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog({required this.device});
  final PairedDevice device;

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  String? _error;

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.device.lastKnownIp ?? '');
    _port = TextEditingController(text: '${widget.device.lastKnownPort ?? 47653}');
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Адрес устройства «${widget.device.deviceName}»'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Сервер принимающего устройства в локальной сети. Адрес обычно совпадает с IP-адресом, показанным в окне «Синхронизация» на том устройстве.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 12),
            TextField(controller: _host, autofocus: true, decoration: const InputDecoration(labelText: 'IP-адрес или имя хоста *', hintText: '192.168.1.25', prefixIcon: Icon(Icons.lan_outlined, size: 18)), onChanged: (_) => setState(() => _error = null)),
            const SizedBox(height: 10),
            TextField(controller: _port, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Порт *', prefixIcon: Icon(Icons.numbers_rounded, size: 18)), onChanged: (_) => setState(() => _error = null)),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 13))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton.icon(
          onPressed: () {
            final host = _host.text.trim();
            final port = int.tryParse(_port.text.trim());
            if (host.isEmpty) {
              setState(() => _error = 'Укажите IP-адрес или имя хоста.');
              return;
            }
            if (port == null || port < 1 || port > 65535) {
              setState(() => _error = 'Порт должен быть числом от 1 до 65535.');
              return;
            }
            Navigator.of(context).pop((host: host, port: port));
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Сохранить'),
        ),
      ],
    );
  }
}
