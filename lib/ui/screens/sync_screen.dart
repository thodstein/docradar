import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/archive/on_demand/wake_on_lan.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../core/utils/dr_date.dart';
import '../../services/sync/sync_client.dart';
import '../../services/sync/sync_discovery.dart';
import '../../services/sync/sync_folder_transport.dart' show SyncFolderResult;
import '../../services/sync/sync_log.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  List<PairedDevice> _devices = const [];
  List<SyncConflictRow> _conflicts = const [];
  List<SyncLogEntry> _log = const [];
  int _pending = 0;
  bool _loading = true;
  bool _working = false;
  String? _message;
  bool _messageIsError = false;
  String? _lastRunSummary;
  bool _showAllConflicts = false;
  List<SyncDiscoveredDevice> _nearby = const [];
  bool _scanningNearby = false;
  bool _scannedNearby = false;
  late final TextEditingController _folderCtrl;
  late final TextEditingController _webdavFolderCtrl;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    final controller = AppScope.read(context);
    _folderCtrl = TextEditingController(text: _safeSyncFolder(controller));
    _webdavFolderCtrl = TextEditingController(
      text: _safeWebDavFolder(controller),
    );
    // ignore: discarded_futures
    _reload();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  static String _safeSyncFolder(AppController controller) {
    try {
      return controller.settings.syncFolderPath;
    } catch (_) {
      return '';
    }
  }

  static String _safeWebDavFolder(AppController controller) {
    try {
      final f = controller.settings.webdavSyncFolder.trim();
      return f.isEmpty ? 'docradar-sync' : f;
    } catch (_) {
      return 'docradar-sync';
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _folderCtrl.dispose();
    _webdavFolderCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final controller = AppScope.read(context);
    try {
      final devices = await controller.pairedDevices();
      final conflicts = await controller.recentConflicts();
      final pending = await controller.pendingChangelogCount();
      final log = await controller.syncLogEntries();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _conflicts = conflicts;
        _pending = pending;
        _log = log;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _say(String? text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  Future<void> _pickSyncFolder() async {
    final controller = AppScope.read(context);
    try {
      final dir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Выберите папку синхронизации (Syncthing, NAS, облако)',
        initialDirectory: _folderCtrl.text.trim().isEmpty
            ? null
            : _folderCtrl.text.trim(),
      );
      if (dir == null || !mounted) return;
      _folderCtrl.text = dir;
      await controller.updateSettings((s) => s.syncFolderPath = dir);
      _say('Папка синхронизации сохранена.');
    } catch (e) {
      _say('Не удалось выбрать папку: $e', error: true);
    }
  }

  Future<void> _saveSyncFolder() async {
    final controller = AppScope.read(context);
    await controller.updateSettings(
      (s) => s.syncFolderPath = _folderCtrl.text.trim(),
    );
    _say('Папка синхронизации сохранена.');
  }

  String _formatFolderSummary(SyncFolderResult res, String label) {
    final parts = <String>[
      'отправлено изменений: ${res.pushedEntries}',
      'получено: ${res.pulledEntries}',
      'применено: ${res.appliedEntries}',
      if (res.blobsUploaded > 0) 'файлов отправлено: ${res.blobsUploaded}',
      if (res.blobsDownloaded > 0) 'файлов получено: ${res.blobsDownloaded}',
      if (res.blobsFailed > 0) 'ожидают файлы: ${res.blobsFailed}',
      if (res.conflicts > 0) 'конфликтов: ${res.conflicts}',
    ];
    return '$label завершена: ${parts.join(' · ')}';
  }

  Future<void> _syncFolder() async {
    final controller = AppScope.read(context);
    setState(() {
      _lastRunSummary = null;
      _message = null;
      _messageIsError = false;
    });
    await controller.updateSettings(
      (s) => s.syncFolderPath = _folderCtrl.text.trim(),
    );
    final res = await controller.syncWithFolder();
    if (!mounted) return;
    if (res == null) {
      _say(
        controller.errorMessage ?? 'Синхронизация через папку не удалась.',
        error: true,
      );
    } else {
      setState(() {
        _message = null;
        _messageIsError = false;
        _lastRunSummary = _formatFolderSummary(
          res,
          'Синхронизация через папку',
        );
      });
    }
    await _reload();
  }

  Future<void> _saveWebDavFolder() async {
    final controller = AppScope.read(context);
    final folder = _webdavFolderCtrl.text.trim().isEmpty
        ? 'docradar-sync'
        : _webdavFolderCtrl.text.trim();
    _webdavFolderCtrl.text = folder;
    await controller.updateSettings((s) => s.webdavSyncFolder = folder);
    _say('Папка WebDAV-синхронизации сохранена: $folder');
  }

  Future<void> _syncWebDav() async {
    final controller = AppScope.read(context);
    setState(() {
      _lastRunSummary = null;
      _message = null;
      _messageIsError = false;
    });
    final folder = _webdavFolderCtrl.text.trim().isEmpty
        ? 'docradar-sync'
        : _webdavFolderCtrl.text.trim();
    _webdavFolderCtrl.text = folder;
    await controller.updateSettings((s) => s.webdavSyncFolder = folder);
    final res = await controller.syncWithWebDav();
    if (!mounted) return;
    if (res == null) {
      _say(
        controller.errorMessage ?? 'Синхронизация через WebDAV не удалась.',
        error: true,
      );
    } else {
      setState(() {
        _message = null;
        _messageIsError = false;
        _lastRunSummary = _formatFolderSummary(
          res,
          'Синхронизация через WebDAV',
        );
      });
    }
    await _reload();
  }

  Future<void> _runWebDavDiag() async {
    final controller = AppScope.read(context);
    final folder = _webdavFolderCtrl.text.trim().isEmpty
        ? 'docradar-sync'
        : _webdavFolderCtrl.text.trim();
    setState(() {
      _working = true;
      _message = null;
      _messageIsError = false;
    });
    final report = await controller.testWebDavConnectionFull(
      folderOverride: folder,
    );
    if (!mounted) return;
    setState(() => _working = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              report.ok ? Icons.verified_rounded : Icons.error_outline_rounded,
              color: report.ok
                  ? const Color(0xFF15803D)
                  : Theme.of(ctx).colorScheme.error,
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('Диагностика WebDAV')),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(report.summary),
              const SizedBox(height: 10),
              for (final step in report.steps)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    step.ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
                    color: step.ok
                        ? const Color(0xFF15803D)
                        : Theme.of(ctx).colorScheme.error,
                    size: 18,
                  ),
                  title: Text(step.name),
                  subtitle: Text(step.message),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportDelta() async {
    final controller = AppScope.read(context);
    File? scratch;
    try {
      final stamp = formatIsoDate(DateTime.now()).replaceAll('-', '');
      // Export to an isolated scratch file first, then hand the bytes to the
      // system save dialog (works on desktop and mobile).
      final scratchDir = Directory(
        '${controller.vaultDir.path}${Platform.pathSeparator}tmp${Platform.pathSeparator}drsync_export',
      );
      scratch = File(
        '${scratchDir.path}${Platform.pathSeparator}docradar_$stamp.drsync',
      );
      final out = await controller.exportDeltaArchive(scratch);
      if (!mounted) return;
      if (out == null) {
        _say(
          controller.errorMessage ?? 'Не удалось экспортировать дельта-архив.',
          error: true,
        );
        return;
      }
      final bytes = await out.readAsBytes();
      final saved = await saveBytesInteractive(
        fileName: 'docradar_$stamp.drsync',
        bytes: bytes,
        dialogTitle: 'Сохранить зашифрованный дельта-архив',
      );
      if (!mounted) return;
      if (!saved) {
        _say('Экспорт отменён.');
      } else {
        _say(
          'Дельта-архив .drsync сохранён. Перенесите его на другое устройство любым способом и импортируйте там.',
        );
      }
    } catch (e) {
      _say('Не удалось экспортировать дельта-архив: $e', error: true);
    } finally {
      try {
        if (scratch != null && scratch.parent.existsSync())
          await scratch.parent.delete(recursive: true);
      } catch (_) {}
    }
    await _reload();
  }

  Future<void> _importDelta() async {
    final controller = AppScope.read(context);
    File? scratch;
    try {
      final picked = await pickAndReadFile(
        dialogTitle: 'Выберите файл .drsync',
      );
      if (picked == null || !mounted) return;
      scratch = await writeScratchFile(
        picked.$1.endsWith('.drsync') ? picked.$1 : '${picked.$1}.drsync',
        picked.$2,
      );
      final res = await controller.importDeltaArchive(scratch);
      if (!mounted) return;
      if (res == null) {
        _say(
          controller.errorMessage ?? 'Не удалось импортировать дельта-архив.',
          error: true,
        );
      } else {
        _say(
          'Импорт завершён: записей ${res.total}, применено ${res.applied}${res.conflicts > 0 ? ', конфликтов ${res.conflicts}' : ''}.',
        );
      }
    } catch (e) {
      _say('Не удалось импортировать дельта-архив: $e', error: true);
    } finally {
      try {
        if (scratch != null && scratch.existsSync()) await scratch.delete();
      } catch (_) {}
    }
    await _reload();
  }

  Future<void> _clearLog() async {
    final controller = AppScope.read(context);
    final ok = await confirmAction(
      context,
      title: 'Очистить журнал синхронизации?',
      message:
          'История запусков синхронизации на этом устройстве будет удалена.',
      confirmLabel: 'Очистить',
    );
    if (!ok || !mounted) return;
    await controller.clearSyncLog();
    await _reload();
  }

  Future<void> _startServer() async {
    final controller = AppScope.read(context);
    setState(() {
      _working = true;
      _message = null;
      _messageIsError = false;
    });
    final err = await controller.startSyncServer();
    if (!mounted) return;
    setState(() => _working = false);
    _say(
      err ?? 'Сервер синхронизации запущен на этом устройстве.',
      error: err != null,
    );
    await _reload();
  }

  Future<void> _stopServer() async {
    final controller = AppScope.read(context);
    await controller.stopSyncServer();
    _say('Сервер синхронизации остановлен.');
    await _reload();
  }

  Future<void> _newPairing() async {
    final controller = AppScope.read(context);
    setState(() {
      _working = true;
      _message = null;
      _messageIsError = false;
    });
    final session = await controller.createPairing();
    if (!mounted) return;
    setState(() => _working = false);
    if (session == null) {
      _say(
        controller.errorMessage ?? 'Не удалось создать код сопряжения.',
        error: true,
      );
    }
  }

  Future<void> _syncNow(PairedDevice device) async {
    final controller = AppScope.read(context);
    setState(() => _lastRunSummary = null);
    final result = await controller.syncWithDevice(device);
    if (!mounted) return;
    if (result == null) {
      _say(controller.errorMessage ?? 'Синхронизация не удалась.', error: true);
    } else {
      setState(() {
        _message = null;
        _messageIsError = false;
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
      if (controller.liveConnected) {
        _say('Живая синхронизация подключена.');
      } else {
        _say(
          'Нет доступного устройства для живой синхронизации. Проверьте адрес и запущенный сервер.',
          error: true,
        );
      }
    } else {
      await controller.disconnectLiveSync();
      if (!mounted) return;
      _say('Живая синхронизация отключена.');
    }
  }

  Future<void> _revoke(PairedDevice device, bool revoke) async {
    final controller = AppScope.read(context);
    if (!revoke) {
      final ok = await confirmAction(
        context,
        title: 'Восстановить доступ устройства?',
        message:
            'Устройство «${device.deviceName}» снова сможет синхронизироваться с этим хранилищем.',
        confirmLabel: 'Восстановить',
        destructive: false,
      );
      if (!ok || !mounted) return;
    } else {
      final ok = await confirmAction(
        context,
        title: 'Отозвать устройство?',
        message:
            'Устройство «${device.deviceName}» потеряет доступ к хранилищу. Его ключ сопряжения будет отклоняться сервером.',
        confirmLabel: 'Отозвать',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await controller.revokeDevice(device.deviceId, revoke);
    await _reload();
  }

  Future<void> _removeDevice(PairedDevice device) async {
    final controller = AppScope.read(context);
    final ok = await confirmAction(
      context,
      title: 'Удалить устройство?',
      message:
          'Запись о сопряжении с «${device.deviceName}» будет удалена. Для повторной синхронизации потребуется новое сопряжение по QR-коду.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await controller.removePairedDevice(device.deviceId);
    await _reload();
  }

  Future<void> _scanNearby() async {
    final controller = AppScope.read(context);
    if (_scanningNearby) return;
    setState(() {
      _scanningNearby = true;
      _scannedNearby = false;
    });
    final found = await controller.discoverSyncDevices(
      timeout: const Duration(seconds: 4),
    );
    if (!mounted) return;
    setState(() {
      _nearby = found;
      _scanningNearby = false;
      _scannedNearby = true;
    });
    if (found.isEmpty) {
      _say(
        'Устройства DocRadar в локальной сети не найдены. Проверьте Wi-Fi и запущенный сервер на другом устройстве или укажите IP-адрес вручную.',
        error: true,
      );
    } else {
      _say('Найдено устройств: ${found.length}.');
    }
  }

  Future<void> _applyNearbyAddress(
    PairedDevice device,
    SyncDiscoveredDevice found,
  ) async {
    final controller = AppScope.read(context);
    await controller.updatePairedDeviceAddress(
      device,
      host: found.host,
      port: found.port,
    );
    await _reload();
    _say(
      'Адрес устройства «${device.deviceName}» обновлён: ${found.host}:${found.port}',
    );
  }

  PairedDevice? _pairedForNearby(SyncDiscoveredDevice found) {
    for (final d in _devices) {
      if (found.deviceId != null && d.deviceId == found.deviceId) return d;
    }
    return null;
  }

  Future<void> _editAddress(PairedDevice device) async {
    final controller = AppScope.read(context);
    final result = await showDialog<({String host, int port})>(
      context: context,
      builder: (_) => _AddressDialog(device: device),
    );
    if (result == null || !mounted) return;
    await controller.updatePairedDeviceAddress(
      device,
      host: result.host,
      port: result.port,
    );
    await _reload();
    _say('Адрес устройства сохранён.');
  }

  Future<void> _editNetwork(PairedDevice device) async {
    final controller = AppScope.read(context);
    final result = await showDialog<_NetworkConfig>(
      context: context,
      builder: (_) => _NetworkDialog(device: device),
    );
    if (result == null || !mounted) return;
    await controller.updatePairedDeviceNetworking(
      device,
      deviceRole: result.role,
      vpnHost: result.vpnHost,
      vpnPort: result.vpnPort,
      macAddress: result.macAddress,
      fallbackMirrorEnabled: result.fallbackMirror,
    );
    await _reload();
    _say('Роль, VPN, MAC и зеркало устройства сохранены.');
  }

  Future<void> _resolve(
    SyncConflictRow conflict, {
    required bool useRemote,
  }) async {
    final controller = AppScope.read(context);
    try {
      await controller.resolveConflict(conflict, useRemote: useRemote);
      _say('Конфликт отмечен как решённый.');
    } catch (e) {
      _say('Не удалось решить конфликт: $e', error: true);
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
    final visibleConflicts = _showAllConflicts
        ? conflicts
        : conflicts.take(5).toList();
    final busy = _working || controller.syncing;
    final hasAddressable = _devices.any(
      (d) =>
          d.isRevoked == 0 &&
          (d.lastKnownIp ?? '').isNotEmpty &&
          (d.lastKnownPort ?? 0) > 0,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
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
                    if (controller.isPortable) ...[
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('portable-webdav-banner'),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Icon(Icons.enhanced_encryption_outlined, size: 22),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 680),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Portable-режим: рекомендуем WebDAV по HTTPS (порт 443)',
                                    style: Theme.of(context).textTheme.titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Работает без прав администратора и через корпоративный файрвол: все дельты и файлы уходят уже зашифрованными (AES-256-GCM).',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => context.go('/settings'),
                              icon: const Icon(Icons.settings_outlined, size: 16),
                              label: const Text('Настроить WebDAV'),
                            ),
                          ],
                        ),
                      ),
                    ],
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
                      _MessageBar(
                        text: _message!,
                        isError: _messageIsError,
                        onClose: () => _say(null),
                      ),
                    ],
                    if (_lastRunSummary != null) ...[
                      const SizedBox(height: 10),
                      _MessageBar(
                        text: _lastRunSummary!,
                        isError: false,
                        onClose: () => setState(() => _lastRunSummary = null),
                      ),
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
                            subtitle: serverRunning
                                ? 'Принимает сопряжённые устройства в локальной сети'
                                : 'Запустите сервер, чтобы принимать другие устройства',
                            icon: Icons.dns_outlined,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    SoftIcon(
                                      icon: serverRunning
                                          ? Icons.wifi_tethering_rounded
                                          : Icons.wifi_tethering_off_rounded,
                                      color: serverRunning
                                          ? DocRadarColors.trafficOk
                                          : DocRadarColors.trafficNeutral,
                                      size: 40,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            serverRunning
                                                ? 'Сервер работает'
                                                : 'Сервер остановлен',
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            serverRunning
                                                ? 'Порт ${actualPort ?? controller.settings.syncPort} · имя хоста: ${controller.device.name} · устройств в сети: ${_devices.where((d) => d.isRevoked == 0).length}'
                                                : 'Настройки порта: ${controller.settings.syncPort} (изменяются в разделе «Настройки»). windows-брандмауэр может запросить разрешение для приложения.',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                  height: 1.35,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (!serverRunning)
                                      FilledButton.icon(
                                        onPressed: busy ? null : _startServer,
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Запустить сервер'),
                                      )
                                    else ...[
                                      OutlinedButton.icon(
                                        onPressed: busy ? null : _stopServer,
                                        icon: const Icon(
                                          Icons.stop_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Остановить'),
                                      ),
                                      FilledButton.icon(
                                        onPressed: busy ? null : _newPairing,
                                        icon: const Icon(
                                          Icons.qr_code_2_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          sessionActive
                                              ? 'Новый QR-код'
                                              : 'Сопрячь устройство по QR',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Сопряжение: на Android-устройстве откройте DocRadar → «Присоединиться к хранилищу» → сканирование QR и введите пароль хранилища. Код действует 2 минуты. Обмен идёт только по локальной сети.',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    height: 1.45,
                                  ),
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
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: DocRadarColors.trafficWarning
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'действует ${_remaining(session.expiresAt)}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: DocRadarColors.trafficWarning,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              child: Center(
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: QrImageView(
                                        data: session.payloadJson,
                                        version: QrVersions.auto,
                                        size: 236,
                                        backgroundColor: Colors.white,
                                        eyeStyle: const QrEyeStyle(
                                          eyeShape: QrEyeShape.square,
                                          color: Colors.black,
                                        ),
                                        dataModuleStyle:
                                            const QrDataModuleStyle(
                                              dataModuleShape:
                                                  QrDataModuleShape.square,
                                              color: Colors.black,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'Код: ',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                        SelectableText(
                                          session.code,
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 2,
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Адрес сервера: ${session.host}:${session.port}',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      alignment: WrapAlignment.center,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: () async {
                                            await ClipboardGuard.copy(
                                              session.payloadJson,
                                            );
                                            if (context.mounted)
                                              showSnack(
                                                context,
                                                'Ссылка сопряжения скопирована в буфер обмена.',
                                              );
                                          },
                                          icon: const Icon(
                                            Icons.copy_rounded,
                                            size: 16,
                                          ),
                                          label: const Text(
                                            'Копировать ссылку',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (session != null)
                            SectionCard(
                              title: 'Код сопряжения истёк',
                              subtitle: 'Создайте новый QR-код — он действует 2 минуты',
                              icon: Icons.timer_off_outlined,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FilledButton.tonalIcon(
                                  onPressed: busy ? null : _newPairing,
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Создать новый QR-код'),
                                ),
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
                                  onChanged: busy || !hasAddressable
                                      ? null
                                      : _toggleLive,
                                  title: const Text(
                                    'Подключить живую синхронизацию',
                                  ),
                                  subtitle: Text(
                                    !hasAddressable
                                        ? 'Нет устройства с известным адресом. Выполните сопряжение или укажите адрес вручную.'
                                        : (controller.liveConnected
                                              ? 'Подключено: изменения синхронизируются автоматически'
                                              : 'Использует первое активное устройство с известным адресом'),
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ),
                                if (controller.syncing &&
                                    controller.syncProgress != null) ...[
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: controller.syncProgress!.fraction,
                                      minHeight: 7,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${controller.syncProgress!.stage} · ${(controller.syncProgress!.fraction * 100).round()}%',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SectionCard(
                            title: 'Папка синхронизации (Syncthing / NAS / облако)',
                            subtitle: 'Только зашифрованные файлы: deltas/*.drdelta, blobs/*.enc и vault_manifest.json без имён документов',
                            icon: Icons.folder_shared_outlined,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _folderCtrl,
                                        enabled: !busy,
                                        decoration: const InputDecoration(
                                          labelText: 'Локальная папка',
                                          prefixIcon: Icon(
                                            Icons.folder_outlined,
                                            size: 19,
                                          ),
                                        ),
                                        onSubmitted: (_) => _saveSyncFolder(),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      tooltip: 'Выбрать папку',
                                      onPressed: busy ? null : _pickSyncFolder,
                                      icon: const Icon(
                                        Icons.drive_folder_upload_outlined,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: busy ? null : _syncFolder,
                                      icon:
                                          controller.syncing &&
                                              controller.syncProgress != null
                                          ? const SizedBox(
                                              width: 15,
                                              height: 15,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.sync_rounded,
                                              size: 18,
                                            ),
                                      label: const Text(
                                        'Синхронизировать через папку',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: busy ? null : _exportDelta,
                                      icon: const Icon(
                                        Icons.file_upload_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Экспорт .drsync'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: busy ? null : _importDelta,
                                      icon: const Icon(
                                        Icons.file_download_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Импорт .drsync'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Папка может синхронизироваться через Syncthing, NAS или облачный диск. Обмен по USB/без сети — через зашифрованный дельта-архив .drsync (только изменения с последнего экспорта).',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Политика загрузки файлов',
                                          ),
                                          Text(
                                            'Какие оригиналы скачивать автоматически при синхронизации',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    DropdownButton<String>(
                                      value:
                                          const {
                                            'full',
                                            'hybrid',
                                            'on_demand',
                                          }.contains(
                                            controller
                                                .settings
                                                .syncDownloadPolicy,
                                          )
                                          ? controller
                                                .settings
                                                .syncDownloadPolicy
                                          : 'hybrid',
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'full',
                                          child: Text('Полная офлайн-копия'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'hybrid',
                                          child: Text('Гибридная'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'on_demand',
                                          child: Text('По требованию'),
                                        ),
                                      ],
                                      onChanged: busy
                                          ? null
                                          : (v) => controller.updateSettings(
                                              (s) => s.syncDownloadPolicy =
                                                  v ?? 'hybrid',
                                            ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Гибридная: оригиналы срочных и активных документов скачиваются сразу, остальные — при открытии. По требованию: только при открытии документа.',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SectionCard(
                            title: 'WebDAV-синхронизация (Nextcloud / NAS / облако)',
                            subtitle: 'Тот же зашифрованный формат, что и в папке: сервер видит только deltas/*.drdelta, blobs/*.enc и vault_manifest.json',
                            icon: Icons.cloud_sync_outlined,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _webdavFolderCtrl,
                                        enabled: !busy,
                                        decoration: const InputDecoration(
                                          labelText: 'Папка на WebDAV-сервере',
                                          prefixIcon: Icon(
                                            Icons.folder_outlined,
                                            size: 19,
                                          ),
                                        ),
                                        onSubmitted: (_) => _saveWebDavFolder(),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      FilledButton.icon(
                                        onPressed: busy ? null : _syncWebDav,
                                        icon:
                                            controller.syncing &&
                                                controller.syncProgress != null
                                            ? const SizedBox(
                                                width: 15,
                                                height: 15,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : const Icon(
                                                Icons.cloud_sync_outlined,
                                                size: 18,
                                              ),
                                        label: const Text(
                                          'Синхронизировать через WebDAV',
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        key: const Key('sync-webdav-diag-btn'),
                                        onPressed: busy ? null : _runWebDavDiag,
                                        icon: const Icon(
                                          Icons.network_check_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Полный тест WebDAV'),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  controller.settings.webdavUrl.trim().isEmpty
                                      ? 'Адрес WebDAV, логин и пароль задаются в разделе «Настройки → Резервные копии». Там же эти данные используются для резервных копий.'
                                      : 'Сервер: ${controller.settings.webdavUrl.trim()}${controller.settings.webdavUser.trim().isEmpty ? '' : ' · логин: ${controller.settings.webdavUser.trim()}'}. Зашифрованные данные хранятся в папке «${controller.settings.webdavSyncFolder}».',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      right: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionCard(
                            title: 'Поиск устройств в локальной сети',
                            subtitle: 'Автоматическое обнаружение серверов DocRadar по mDNS (_docradar._tcp)',
                            icon: Icons.radar_rounded,
                            trailing: TextButton.icon(
                              onPressed: busy || _scanningNearby
                                  ? null
                                  : _scanNearby,
                              icon: _scanningNearby
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.wifi_find_rounded,
                                      size: 18,
                                    ),
                              label: Text(
                                _scanningNearby ? 'Поиск…' : 'Найти устройства',
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_nearby.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      _scanningNearby
                                          ? 'Идёт поиск устройств в сети…'
                                          : _scannedNearby
                                          ? 'Устройства не найдены. Если сервер запущен, укажите IP-адрес и порт устройства вручную в списке сопряжённых устройств.'
                                          : 'Нажмите «Найти устройства», чтобы обнаружить серверы DocRadar в той же сети. Ручной ввод IP-адреса и сопряжение по QR-коду остаются доступны всегда.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                            height: 1.4,
                                          ),
                                    ),
                                  )
                                else
                                  for (var i = 0; i < _nearby.length; i++) ...[
                                    Builder(
                                      builder: (context) {
                                        final found = _nearby[i];
                                        final paired = _pairedForNearby(found);
                                        return ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: SoftIcon(
                                            icon: Icons.laptop_rounded,
                                            color: paired != null
                                                ? DocRadarColors.trafficOk
                                                : DocRadarColors.petrol,
                                            size: 36,
                                          ),
                                          title: Text(
                                            found.name,
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          subtitle: Text(
                                            '${found.host}:${found.port}${paired != null ? (paired.isRevoked == 0 ? ' · сопряжено' : ' · доступ отозван') : ' · не сопряжено'}',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                          trailing: paired != null
                                              ? (paired.isRevoked == 0
                                                    ? OutlinedButton(
                                                        onPressed: busy
                                                            ? null
                                                            : () =>
                                                                  _applyNearbyAddress(
                                                                    paired,
                                                                    found,
                                                                  ),
                                                        child: const Text(
                                                          'Обновить адрес',
                                                        ),
                                                      )
                                                    : null)
                                              : Tooltip(
                                                  message: 'Чтобы подключить это устройство, отсканируйте его QR-код при присоединении к хранилищу',
                                                  child: Icon(
                                                    Icons
                                                        .qr_code_scanner_rounded,
                                                    size: 20,
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                ),
                                        );
                                      },
                                    ),
                                    if (i < _nearby.length - 1)
                                      const Divider(height: 1),
                                  ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SectionCard(
                            title:
                                'Сопряжённые устройства · ${_devices.length}',
                            subtitle: 'Каждое устройство имеет свой ключ; отозванные не могут обмениваться данными',
                            icon: Icons.devices_rounded,
                            trailing: IconButton(
                              tooltip: 'Обновить список',
                              onPressed: busy ? null : _reload,
                              icon: const Icon(Icons.refresh_rounded, size: 20),
                            ),
                            child: _loading
                                ? const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 24),
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  )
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
                                      for (
                                        var i = 0;
                                        i < _devices.length;
                                        i++
                                      ) ...[
                                        _DeviceTile(
                                          device: _devices[i],
                                          syncing: controller.syncing,
                                          onSync: () => _syncNow(_devices[i]),
                                          onRevoke: () => _revoke(
                                            _devices[i],
                                            _devices[i].isRevoked == 0,
                                          ),
                                          onRemove: () =>
                                              _removeDevice(_devices[i]),
                                          onEditAddress: () =>
                                              _editAddress(_devices[i]),
                                          onEditNetwork: () =>
                                              _editNetwork(_devices[i]),
                                        ),
                                        if (i < _devices.length - 1)
                                          const Divider(height: 1),
                                      ],
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 14),
                          SectionCard(
                            title:
                                'Конфликты синхронизации${conflicts.isEmpty ? '' : ' · открытых: ${conflicts.length}'}',
                            subtitle: 'Поля, изменённые на двух устройствах одновременно. Правило: побеждает более поздняя отметка HLC; при равенстве — большее значение',
                            icon: Icons.call_split_rounded,
                            trailing: conflictTotal > 0
                                ? TextButton(
                                    onPressed: () => setState(
                                      () => _showAllConflicts =
                                          !_showAllConflicts,
                                    ),
                                    child: Text(
                                      _showAllConflicts
                                          ? 'Свернуть'
                                          : 'Показать все ($conflictTotal)',
                                    ),
                                  )
                                : null,
                            child: _loading
                                ? const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 24),
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  )
                                : conflicts.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    child: EmptyState(
                                      icon: Icons.verified_outlined,
                                      title: conflictTotal == 0
                                          ? 'Конфликтов нет'
                                          : 'Все конфликты решены',
                                      message: conflictTotal == 0
                                          ? 'Если два устройства изменят одно и то же поле до синхронизации, запись появится здесь — вы сможете выбрать локальное или удалённое значение.'
                                          : 'Открытых конфликтов не осталось. Решённые записи остаются в журнале.',
                                    ),
                                  )
                                : Column(
                                    children: [
                                      for (final c in visibleConflicts)
                                        _ConflictTile(
                                          conflict: c,
                                          onResolve: (useRemote) =>
                                              _resolve(c, useRemote: useRemote),
                                        ),
                                      if (!_showAllConflicts &&
                                          conflicts.length >
                                              visibleConflicts.length)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            'Показаны первые 5 из ${conflicts.length} открытых.',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 14),
                          SectionCard(
                            title: 'Журнал синхронизации',
                            subtitle: 'Последние запуски на этом устройстве (без названий документов)',
                            icon: Icons.history_rounded,
                            trailing: _log.isEmpty
                                ? null
                                : TextButton(
                                    onPressed: busy ? null : _clearLog,
                                    child: const Text('Очистить'),
                                  ),
                            child: _log.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Text(
                                      'Запусков синхронизации ещё не было.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  )
                                : Column(
                                    children: [
                                      for (
                                        var i = 0;
                                        i < _log.length && i < 20;
                                        i++
                                      ) ...[
                                        _SyncLogTile(entry: _log[i]),
                                        if (i < _log.length - 1 && i < 19)
                                          const Divider(height: 1),
                                      ],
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
      },
    );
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
  const _StatusBanner({
    required this.serverRunning,
    required this.liveConnected,
    required this.pending,
    required this.deviceCount,
    required this.syncing,
    required this.progress,
  });

  final bool serverRunning;
  final bool liveConnected;
  final int pending;
  final int deviceCount;
  final bool syncing;
  final SyncProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = syncing
        ? DocRadarColors.trafficInProgress
        : (serverRunning || liveConnected
              ? DocRadarColors.petrol
              : DocRadarColors.trafficNeutral);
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
          Row(
            children: [
              SoftIcon(
                icon: syncing
                    ? Icons.sync_rounded
                    : (serverRunning
                          ? Icons.wifi_tethering_rounded
                          : Icons.sync_problem_rounded),
                color: color,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    _BannerFact(
                      label: 'Сервер',
                      value: serverRunning ? 'запущен' : 'остановлен',
                      color: serverRunning
                          ? DocRadarColors.trafficOk
                          : DocRadarColors.trafficNeutral,
                    ),
                    _BannerFact(
                      label: 'Живая связь',
                      value: liveConnected ? 'подключена' : 'нет',
                      color: liveConnected
                          ? DocRadarColors.trafficOk
                          : DocRadarColors.trafficNeutral,
                    ),
                    _BannerFact(
                      label: 'Устройств',
                      value: '$deviceCount',
                      color: DocRadarColors.petrol,
                    ),
                    _BannerFact(
                      label: 'Изменений в журнале',
                      value: '$pending',
                      color: pending > 0
                          ? DocRadarColors.trafficWarning
                          : DocRadarColors.trafficOk,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (syncing && progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: progress!.fraction,
                minHeight: 7,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Синхронизация: ${progress!.stage} · ${(progress!.fraction * 100).round()}%',
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BannerFact extends StatelessWidget {
  const _BannerFact({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            value,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _MessageBar extends StatelessWidget {
  const _MessageBar({required this.text, required this.isError, this.onClose});
  final String text;
  final bool isError;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError
        ? DocRadarColors.trafficOverdue
        : DocRadarColors.trafficOk;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              tooltip: 'Скрыть',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: Icon(Icons.close_rounded, size: 16, color: color),
            ),
        ],
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.syncing,
    required this.onSync,
    required this.onRevoke,
    required this.onRemove,
    required this.onEditAddress,
    required this.onEditNetwork,
  });

  final PairedDevice device;
  final bool syncing;
  final VoidCallback onSync;
  final VoidCallback onRevoke;
  final VoidCallback onRemove;
  final VoidCallback onEditAddress;
  final VoidCallback onEditNetwork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final revoked = device.isRevoked != 0;
    final host = (device.lastKnownIp ?? '').trim();
    final port = device.lastKnownPort ?? 0;
    final hasAddress = host.isNotEmpty && port > 0;
    final lastSync = device.lastSyncAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(device.lastSyncAt!);
    final platformIcon = device.platform.toLowerCase().contains('android')
        ? Icons.android_rounded
        : (device.platform.toLowerCase().contains('win')
              ? Icons.desktop_windows_rounded
              : Icons.devices_other_rounded);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SoftIcon(
                icon: platformIcon,
                color: revoked
                    ? DocRadarColors.trafficNeutral
                    : (hasAddress
                          ? DocRadarColors.petrol
                          : DocRadarColors.trafficWarning),
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          device.deviceName,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            decoration: revoked
                                ? TextDecoration.lineThrough
                                : null,
                            color: revoked
                                ? theme.colorScheme.onSurfaceVariant
                                : null,
                          ),
                        ),
                        if (revoked)
                          _Tag(
                            label: 'отозвано',
                            color: DocRadarColors.trafficOverdue,
                          )
                        else if (hasAddress)
                          _Tag(
                            label: 'готово к обмену',
                            color: DocRadarColors.trafficOk,
                          )
                        else
                          _Tag(
                            label: 'нужен адрес',
                            color: DocRadarColors.trafficWarning,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${device.platform}${hasAddress ? ' · $host:$port' : ' · адрес неизвестен'}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${device.deviceRole == 'on_demand_client' ? 'Клиент по требованию' : 'ПК — главное хранилище'}'
                      '${(device.vpnHost ?? '').trim().isNotEmpty ? ' · VPN ${device.vpnHost}:${device.vpnPort}' : ''}'
                      '${(device.macAddress ?? '').trim().isNotEmpty ? ' · MAC ${device.macAddress}' : ''}'
                      '${device.fallbackMirrorEnabled == 1 ? ' · зеркало' : ''}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    Text(
                      lastSync == null
                          ? 'Ещё не синхронизировалось'
                          : 'Последняя синхронизация: ${formatDate(lastSync)} ${twoDigits(lastSync.hour)}:${twoDigits(lastSync.minute)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Отпечаток сертификата: ${shortText(device.certFingerprintSha256, max: 24)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Действия с устройством',
                onSelected: (v) {
                  switch (v) {
                    case 'sync':
                      onSync();
                    case 'address':
                      onEditAddress();
                    case 'network':
                      onEditNetwork();
                    case 'wol':
                      () async {
                        final err = await AppScope.read(context).wakePc();
                        if (context.mounted) {
                          showSnack(
                            context,
                            err ??
                                'Magic Packet отправлен: ПК должен включиться в течение 30–60 секунд.',
                            error: err != null,
                          );
                        }
                      }();
                    case 'revoke':
                      onRevoke();
                    case 'remove':
                      onRemove();
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'sync',
                    enabled: !revoked && hasAddress && !syncing,
                    child: const ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.sync_rounded, size: 18),
                      title: Text('Синхронизировать сейчас'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'address',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_location_alt_outlined, size: 18),
                      title: Text('Указать адрес вручную'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'network',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.vpn_lock_rounded, size: 18),
                      title: Text('Роль, VPN и зеркало'),
                    ),
                  ),
                  if (device.deviceRole != 'on_demand_client')
                    const PopupMenuItem(
                      value: 'wol',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.power_settings_new_rounded,
                          size: 18,
                        ),
                        title: Text('Разбудить ПК (WoL)'),
                      ),
                    ),
                  PopupMenuItem(
                    value: 'revoke',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        revoked ? Icons.lock_open_rounded : Icons.block_rounded,
                        size: 18,
                      ),
                      title: Text(
                        revoked ? 'Восстановить доступ' : 'Отозвать устройство',
                      ),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'remove',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: theme.colorScheme.error,
                      ),
                      title: Text(
                        'Удалить запись',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: revoked || !hasAddress || syncing ? null : onSync,
                  icon: syncing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 17),
                  label: Text(syncing ? 'Синхронизация…' : 'Синхронизировать'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onEditAddress,
                icon: const Icon(Icons.edit_location_alt_outlined, size: 17),
                label: const Text('Адрес'),
              ),
            ],
          ),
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
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: color, fontWeight: FontWeight.w800),
      ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: DocRadarColors.trafficWarning,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$entityLabel${conflict.fieldName == '*' || conflict.fieldName.isEmpty ? '' : ' · поле «${conflict.fieldName}»'}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                '${conflict.remoteDeviceName.isEmpty ? 'другое устройство' : conflict.remoteDeviceName} · ${formatDate(DateTime.fromMillisecondsSinceEpoch(conflict.createdAt))}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _valueLine(
                  context,
                  'Локальное значение',
                  _fmt(conflict.localValue),
                  DocRadarColors.petrol,
                ),
                const SizedBox(height: 6),
                _valueLine(
                  context,
                  'Удалённое значение',
                  _fmt(conflict.remoteValue),
                  DocRadarColors.trafficWarning,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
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
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Сущность: ${shortText(conflict.entityId, max: 18)}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _valueLine(
    BuildContext context,
    String label,
    String value,
    Color color,
  ) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 3,
          height: 16,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SelectableText(
                value,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SyncLogTile extends StatelessWidget {
  const _SyncLogTile({required this.entry});
  final SyncLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = entry.ok
        ? DocRadarColors.trafficOk
        : DocRadarColors.trafficOverdue;
    final t = entry.time;
    final stamp =
        '${formatDate(t)} ${twoDigits(t.hour)}:${twoDigits(t.minute)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            entry.ok
                ? Icons.check_circle_outline_rounded
                : Icons.error_outline_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      entry.transportLabelRu,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: DocRadarColors.petrol,
                      ),
                    ),
                    Text(
                      stamp,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (entry.deviceName.isNotEmpty)
                      Text(
                        '· ${entry.deviceName}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  entry.summary,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkConfig {
  const _NetworkConfig({
    required this.role,
    required this.vpnHost,
    required this.vpnPort,
    required this.macAddress,
    required this.fallbackMirror,
  });
  final String role;
  final String vpnHost;
  final int vpnPort;
  final String macAddress;
  final bool fallbackMirror;
}

class _NetworkDialog extends StatefulWidget {
  const _NetworkDialog({required this.device});
  final PairedDevice device;

  @override
  State<_NetworkDialog> createState() => _NetworkDialogState();
}

class _NetworkDialogState extends State<_NetworkDialog> {
  late final TextEditingController _vpnHost;
  late final TextEditingController _vpnPort;
  late final TextEditingController _mac;
  late String _role;
  late bool _mirror;
  String? _error;

  @override
  void initState() {
    super.initState();
    _role = widget.device.deviceRole == 'on_demand_client'
        ? 'on_demand_client'
        : 'primary_vault';
    _vpnHost = TextEditingController(text: widget.device.vpnHost ?? '');
    _vpnPort = TextEditingController(text: '${widget.device.vpnPort}');
    _mac = TextEditingController(text: widget.device.macAddress ?? '');
    _mirror = widget.device.fallbackMirrorEnabled == 1;
  }

  @override
  void dispose() {
    _vpnHost.dispose();
    _vpnPort.dispose();
    _mac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final mirrorFolder = controller.settings.syncFolderPath.trim();
    return AlertDialog(
      title: Text('Сеть и роль «${widget.device.deviceName}»'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _role,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Роль устройства',
                  prefixIcon: Icon(Icons.devices_rounded, size: 18),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'primary_vault',
                    child: Text('ПК — главное хранилище (Primary Vault)'),
                  ),
                  DropdownMenuItem(
                    value: 'on_demand_client',
                    child: Text('Android — клиент по требованию (On-Demand)'),
                  ),
                ],
                onChanged: (v) => setState(() => _role = v ?? 'primary_vault'),
              ),
              const SizedBox(height: 12),
              Text(
                'Каскад подключения: LAN 800 мс → личный VPN → зеркало → офлайн',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _vpnHost,
                decoration: const InputDecoration(
                  labelText: 'VPN-адрес ПК (Tailscale/WireGuard)',
                  hintText: '100.64.0.15',
                  prefixIcon: Icon(Icons.vpn_lock_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _vpnPort,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'VPN-порт',
                  prefixIcon: Icon(Icons.numbers_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _mac,
                decoration: const InputDecoration(
                  labelText: 'MAC-адрес (для Wake-on-LAN)',
                  hintText: 'AA:BB:CC:DD:EE:FF',
                  prefixIcon: Icon(Icons.power_settings_new_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _mirror,
                onChanged: (v) => setState(() => _mirror = v),
                title: const Text('Разрешить fallback-зеркало'),
                subtitle: Text(
                  mirrorFolder.isEmpty
                      ? 'Папка синхронизации/зеркала в настройках пока не задана'
                      : 'Зеркало: $mirrorFolder',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () {
            final host = _vpnHost.text.trim();
            if (host.isNotEmpty &&
                (host.contains('://') ||
                    host.contains('/') ||
                    host.contains(' ') ||
                    !RegExp(r'^[A-Za-z0-9._:\[\]-]+$').hasMatch(host))) {
              setState(
                () => _error = 'VPN-адрес укажите без схемы и пути (например 100.64.0.15).',
              );
              return;
            }
            final port = int.tryParse(_vpnPort.text.trim());
            if (port == null || port < 1 || port > 65535) {
              setState(() => _error = 'VPN-порт должен быть от 1 до 65535.');
              return;
            }
            var normalizedMac = _mac.text.trim();
            if (normalizedMac.isNotEmpty) {
              try {
                normalizedMac = WakeOnLanService.normalizeMac(normalizedMac);
              } on FormatException {
                setState(
                  () => _error = 'Некорректный MAC-адрес (пример: AA:BB:CC:DD:EE:FF).',
                );
                return;
              }
            }
            Navigator.pop(
              context,
              _NetworkConfig(
                role: _role,
                vpnHost: host,
                vpnPort: port,
                macAddress: normalizedMac,
                fallbackMirror: _mirror,
              ),
            );
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Сохранить'),
        ),
      ],
    );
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
    _port = TextEditingController(
      text: '${widget.device.lastKnownPort ?? 47653}',
    );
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
            Text(
              'Сервер принимающего устройства в локальной сети. Адрес обычно совпадает с IP-адресом, показанным в окне «Синхронизация» на том устройстве.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _host,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'IP-адрес или имя хоста *',
                hintText: '192.168.1.25',
                prefixIcon: Icon(Icons.lan_outlined, size: 18),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _port,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Порт *',
                prefixIcon: Icon(Icons.numbers_rounded, size: 18),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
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
