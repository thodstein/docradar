import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' show FileType;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/utils/dr_date.dart';
import '../../services/backup_service.dart';
import '../../services/desktop_service.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _deviceName = TextEditingController();
  final _davUrl = TextEditingController();
  final _davUser = TextEditingController();
  final _davFolder = TextEditingController();
  final _davPwd = TextEditingController();
  int _davRetention = 7;
  bool _davPwdLoaded = false;
  bool _initializedFromSettings = false;

  List<BackupFileInfo> _backups = const [];
  bool _working = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.of(context);
    if (!_initializedFromSettings) {
      _initializedFromSettings = true;
      _deviceName.text = controller.device.name;
      final s = controller.settings;
      _davUrl.text = s.webdavUrl;
      _davUser.text = s.webdavUser;
      _davFolder.text = s.webdavFolder;
      _davRetention = s.webdavRetention.clamp(1, 60);
      // ignore: discarded_futures
      _loadDavPassword();
      // ignore: discarded_futures
      _loadBackups();
    }
  }

  @override
  void dispose() {
    _deviceName.dispose();
    _davUrl.dispose();
    _davUser.dispose();
    _davFolder.dispose();
    _davPwd.dispose();
    super.dispose();
  }

  Future<void> _loadDavPassword() async {
    try {
      final pwd = await AppScope.read(context).readWebDavPassword();
      if (!mounted) return;
      if (pwd != null) _davPwd.text = pwd;
      setState(() => _davPwdLoaded = true);
    } catch (_) {
      if (mounted) setState(() => _davPwdLoaded = true);
    }
  }

  Future<void> _loadBackups() async {
    final controller = AppScope.read(context);
    try {
      final list = controller.backupService.listLocalBackups(controller.vaultDir);
      if (mounted) setState(() => _backups = list);
    } catch (_) {
      if (mounted) setState(() => _backups = const []);
    }
  }

  void _say(String? text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  Future<void> _guard(Future<void> Function() run) async {
    if (_working) return;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      await run();
    } catch (e) {
      _say('Ошибка: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _setTheme(String mode) async {
    final controller = AppScope.read(context);
    await controller.updateSettings((s) => s.themeMode = mode);
  }

  Future<void> _saveDeviceName() async {
    final controller = AppScope.read(context);
    final name = _deviceName.text.trim();
    if (name.isEmpty) {
      _say('Имя устройства не может быть пустым.', error: true);
      return;
    }
    await controller.renameDevice(name);
    _say('Имя устройства сохранено: $name.');
  }

  Future<void> _changePassword() async {
    final controller = AppScope.read(context);
    final result = await showDialog<({String current, String next})>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (result == null || !mounted) return;
    await _guard(() async {
      final err = await controller.changeMasterPassword(result.current, result.next);
      if (err == null) {
        _say('Мастер-пароль изменён. Ключ шифрования перевёрнут новым паролем; резервные копии, созданные ранее, открываются старым паролем.');
      } else {
        _say(err, error: true);
      }
    });
  }

  Future<void> _regenerateRecoveryKey() async {
    final ok = await confirmAction(
      context,
      title: 'Создать новый код восстановления?',
      message: 'Текущий код восстановления перестанет действовать. Убедитесь, что сможете сразу сохранить новый код в надёжном месте (бумага или менеджер паролей).',
      confirmLabel: 'Создать новый код',
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await _guard(() async {
      final key = await controller.regenerateRecoveryKey();
      if (key == null) {
        _say(controller.errorMessage ?? 'Не удалось создать новый код восстановления.', error: true);
        return;
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _RecoveryKeyDialog(keyValue: key),
      );
      _say('Код восстановления обновлён. Сохраните его в надёжном месте.');
    });
  }

  Future<void> _toggleBiometrics(bool enable) async {
    final controller = AppScope.read(context);
    await _guard(() async {
      if (enable) {
        final err = await controller.enableBiometrics();
        _say(err ?? 'Вход по биометрии включён.', error: err != null);
      } else {
        await controller.disableBiometrics();
        _say('Вход по биометрии отключён.');
      }
    });
  }

  Future<void> _panicLock() async {
    final ok = await confirmAction(
      context,
      title: 'Экстренная блокировка (Panic Lock)?',
      message: 'Хранилище будет немедленно заблокировано, ключи в памяти затёрты, временные файлы удалены, окно скрыто. Для возврата потребуется мастер-пароль.',
      confirmLabel: 'Заблокировать сейчас',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.panicLock();
  }

  Future<void> _createBackup({bool upload = false}) async {
    final controller = AppScope.read(context);
    await _guard(() async {
      final file = await controller.createBackup(uploadWebDav: upload);
      await _loadBackups();
      if (file == null) {
        _say(controller.errorMessage ?? 'Не удалось создать резервную копию.', error: true);
      } else if (controller.errorMessage != null) {
        _say('Копия создана локально (${p.basename(file.path)}), но загрузка в WebDAV не удалась: ${controller.errorMessage}', error: true);
      } else {
        _say('Резервная копия создана: ${p.basename(file.path)}${upload ? ' и загружена в WebDAV' : ''}.');
      }
    });
  }

  Future<void> _restoreFromFile(File file, String displayName) async {
    final controller = AppScope.read(context);
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _BackupPasswordDialog(fileName: displayName),
    );
    if (password == null || !mounted) return;
    await _guard(() async {
      final err = await controller.restoreBackup(file, password);
      if (err == null) {
        _say('Хранилище восстановлено из копии «$displayName». Текущая версия хранилища сохранена рядом как резервная папка .pre-restore.');
      } else {
        _say(err, error: true);
      }
    });
  }

  Future<void> _restoreLocal(BackupFileInfo info) async {
    final controller = AppScope.read(context);
    final file = File(p.join(controller.vaultDir.path, 'backups', p.basename(info.name)));
    if (!file.existsSync()) {
      _say('Файл копии не найден.', error: true);
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'Восстановить хранилище из копии?',
      message: 'Текущее хранилище будет заменено содержимым копии «${info.name}» от ${formatDateTime(info.modifiedAt ?? DateTime.now())}. Текущая версия не удаляется — она будет перемещена в папку с суффиксом .pre-restore.',
      confirmLabel: 'Восстановить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _restoreFromFile(file, info.name);
  }

  Future<void> _pickAndRestore() async {
    final picked = await pickAndReadFile(
      dialogTitle: 'Выбрать резервную копию DocRadar (.drbackup)',
      type: FileType.custom,
      allowedExtensions: const ['drbackup'],
    );
    final pair = picked;
    if (pair == null || !mounted) return;
    File? scratch;
    try {
      scratch = await writeScratchFile(pair.$1, pair.$2);
      await _restoreFromFile(scratch, pair.$1);
    } finally {
      try {
        if (scratch != null && scratch.existsSync()) await scratch.delete();
      } catch (_) {}
    }
  }

  Future<void> _pickIntoVault() async {
    final controller = AppScope.read(context);
    final picked = await pickAndReadFile(
      dialogTitle: 'Добавить резервную копию в папку хранилища',
      type: FileType.custom,
      allowedExtensions: const ['drbackup'],
    );
    if (picked == null || !mounted) return;
    File? scratch;
    try {
      scratch = await writeScratchFile(picked.$1, picked.$2);
      await controller.pickBackupIntoVault(scratch);
      await _loadBackups();
      _say('Копия «${picked.$1}» добавлена в папку резервных копий.');
    } finally {
      try {
        if (scratch != null && scratch.existsSync()) await scratch.delete();
      } catch (_) {}
    }
  }

  Future<void> _deleteBackup(BackupFileInfo info) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить резервную копию?',
      message: 'Файл «${info.name}» (${formatBytes(info.sizeBytes)}) будет удалён с диска.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await _guard(() async {
      await controller.deleteLocalBackup(info.name);
      await _loadBackups();
      _say('Резервная копия удалена.');
    });
  }

  Future<void> _saveWebDav({bool test = false, bool quiet = false}) async {
    final controller = AppScope.read(context);
    final url = _davUrl.text.trim();
    final user = _davUser.text.trim();
    final folder = _davFolder.text.trim().isEmpty ? 'docradar-backups' : _davFolder.text.trim();
    final pwd = _davPwd.text;
    if (url.isNotEmpty && !(url.startsWith('https://') || url.startsWith('http://'))) {
      _say('Адрес WebDAV должен начинаться с https:// или http://', error: true);
      return;
    }
    await _guard(() async {
      await controller.updateSettings((s) {
        s.webdavUrl = url;
        s.webdavUser = user;
        s.webdavFolder = folder;
        s.webdavRetention = _davRetention;
      });
      if (pwd.isEmpty) {
        await controller.saveWebDavPassword('');
      } else {
        await controller.saveWebDavPassword(pwd);
      }
      if (test) {
        if (url.isEmpty || user.isEmpty || pwd.isEmpty) {
          _say('Для проверки заполните адрес, логин и пароль WebDAV.', error: true);
          return;
        }
        final ok = await controller.backupService.testWebDav(url: url, user: user, password: pwd);
        _say(ok ? 'Соединение с WebDAV установлено, папка доступна для записи. Параметры сохранены.' : 'Не удалось подключиться к WebDAV. Проверьте адрес, логин, пароль и доступность сервера. Параметры сохранены.', error: !ok);
      } else if (!quiet) {
        _say('Параметры WebDAV сохранены. Пароль хранится в системном хранилище ключей (Keychain / Credential Manager / Keystore), а не в настройках.');
      }
    });
  }

  Future<void> _saveAndUpload() async {
    await _saveWebDav(quiet: true);
    if (!mounted) return;
    await _createBackup(upload: true);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final s = controller.settings;
    final desktop = DesktopService.instance;
    final isDesktop = desktop.isDesktop;

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 860;
      final pad = wide ? 28.0 : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 48),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeader(
                    title: 'Настройки',
                    subtitle: 'Внешний вид, уведомления, безопасность, резервные копии и рабочее окружение',
                  ),
                  const SizedBox(height: 14),
                  if (_message != null) ...[
                    _SettingsMessage(text: _message!, isError: _messageIsError, onClose: () => setState(() => _message = null)),
                    const SizedBox(height: 12),
                  ],
                  if (controller.busy) ...[
                    BusyStrip(busy: true, label: controller.busyLabel.isEmpty ? 'Выполняется операция…' : controller.busyLabel, progress: controller.progress),
                    const SizedBox(height: 10),
                  ],

                  // ---------------- Appearance ----------------
                  SectionCard(
                    title: 'Внешний вид',
                    icon: Icons.palette_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Тема оформления', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_rounded, size: 18), label: Text('Как в системе')),
                            ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_outlined, size: 18), label: Text('Светлая')),
                            ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_outlined, size: 18), label: Text('Тёмная')),
                          ],
                          selected: {s.themeMode},
                          onSelectionChanged: (sel) => _setTheme(sel.first),
                        ),
                        const SizedBox(height: 8),
                        Text('Тема применяется сразу и сохраняется локально рядом с хранилищем.', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---------------- Notifications ----------------
                  SectionCard(
                    title: 'Уведомления и напоминания',
                    icon: Icons.notifications_active_outlined,
                    child: Column(
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Включить уведомления о сроках'),
                          subtitle: Text(
                            controller.notificationsScheduled > 0
                                ? 'Запланировано напоминаний: ${controller.notificationsScheduled}'
                                : 'Заблаговременные напоминания, сводка дня и уведомление о просрочке',
                            style: theme.textTheme.labelSmall,
                          ),
                          value: s.notificationsEnabled,
                          onChanged: (v) => controller.updateSettings((x) => x.notificationsEnabled = v, reschedule: true),
                        ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const Text('Напоминать заранее'),
                                Text('Основное напоминание за N дней до срока; критические срабатывают по светофору', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                              ]),
                            ),
                            const SizedBox(width: 12),
                            DropdownButton<int>(
                              value: const {1, 2, 3, 5, 7, 10, 14, 30}.contains(s.reminderDaysBefore) ? s.reminderDaysBefore : 3,
                              items: const [
                                DropdownMenuItem(value: 1, child: Text('за 1 день')),
                                DropdownMenuItem(value: 2, child: Text('за 2 дня')),
                                DropdownMenuItem(value: 3, child: Text('за 3 дня')),
                                DropdownMenuItem(value: 5, child: Text('за 5 дней')),
                                DropdownMenuItem(value: 7, child: Text('за 7 дней')),
                                DropdownMenuItem(value: 10, child: Text('за 10 дней')),
                                DropdownMenuItem(value: 14, child: Text('за 14 дней')),
                                DropdownMenuItem(value: 30, child: Text('за 30 дней')),
                              ],
                              onChanged: s.notificationsEnabled ? (v) => controller.updateSettings((x) => x.reminderDaysBefore = v ?? 3, reschedule: true) : null,
                            ),
                          ]),
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Ежедневная сводка'),
                          subtitle: Text('Одно уведомление в день с ближайшими сроками', style: theme.textTheme.labelSmall),
                          value: s.dailyDigestEnabled,
                          onChanged: s.notificationsEnabled ? (v) => controller.updateSettings((x) => x.dailyDigestEnabled = v, reschedule: true) : null,
                        ),
                        if (s.dailyDigestEnabled)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(children: [
                              const Expanded(child: Text('Время сводки')),
                              DropdownButton<int>(
                                value: s.digestHour.clamp(0, 23),
                                items: [for (var h = 0; h < 24; h++) DropdownMenuItem(value: h, child: Text('${twoDigits(h)}:00'))],
                                onChanged: s.notificationsEnabled ? (v) => controller.updateSettings((x) => x.digestHour = v ?? 9, reschedule: true) : null,
                              ),
                            ]),
                          ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(children: [
                            Expanded(
                              child: Text('Проверьте, что уведомления разрешены в системе: Windows — «Параметры → Система → Уведомления», Android — «Настройки → Приложения → DocRadar → Уведомления».', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: () async {
                                await controller.sendTestNotification();
                                _say('Тестовое уведомление отправлено. Если оно не появилось — проверьте системные разрешения.');
                              },
                              icon: const Icon(Icons.notifications_none_rounded, size: 17),
                              label: const Text('Проверить'),
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---------------- Desktop ----------------
                  if (isDesktop) ...[
                    SectionCard(
                      title: 'Рабочий стол${Platform.isWindows ? ' (Windows)' : ''}',
                      subtitle: 'Иконка в трее, автозапуск и горячая клавиша экстренной блокировки',
                      icon: Icons.desktop_windows_outlined,
                      child: Column(
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Иконка в системном трее'),
                            subtitle: Text(desktop.trayReady ? 'Иконка активна: меню «Показать», «Заблокировать», «Синхронизировать»' : 'Иконка появится после включения (нужен перезапуск, если не отобразилась)', style: theme.textTheme.labelSmall),
                            value: s.trayEnabled,
                            onChanged: (v) async {
                              await controller.updateSettings((x) => x.trayEnabled = v);
                              await controller.applyDesktopSettings();
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Сворачивать в трей при закрытии окна'),
                            subtitle: Text('Закрытие окна не завершает программу и не стирает ключи доступа', style: theme.textTheme.labelSmall),
                            value: s.minimizeToTray,
                            onChanged: s.trayEnabled
                                ? (v) async {
                                    await controller.updateSettings((x) => x.minimizeToTray = v);
                                    await controller.applyDesktopSettings();
                                  }
                                : null,
                          ),
                          if (desktop.autostartSupported) ...[
                            const Divider(height: 1),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Запускать при входе в Windows'),
                              subtitle: Text('Запись в HKCU\\…\\Run (без прав администратора). DocRadar запустится в заблокированном виде.', style: theme.textTheme.labelSmall),
                              value: s.autostart,
                              onChanged: (v) async {
                                await controller.updateSettings((x) => x.autostart = v);
                                await controller.unlockAdmin();
                                _say(desktop.autostartEnabled == v ? (v ? 'Автозапуск включён.' : 'Автозапуск отключён.') : 'Не удалось изменить автозапуск — проверьте реестр пользователя.', error: desktop.autostartEnabled != v);
                              },
                            ),
                          ],
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Горячая клавиша экстренной блокировки'),
                            subtitle: Text('${_hotkeyLabel()} — мгновенно скрывает окно, затирает ключи и временные файлы${desktop.hotkeyRegistered ? ' · клавиша зарегистрирована' : ''}', style: theme.textTheme.labelSmall),
                            value: s.panicHotkeyEnabled,
                            onChanged: (v) async {
                              await controller.updateSettings((x) => x.panicHotkeyEnabled = v);
                              await controller.applyDesktopSettings();
                              _say(v ? 'Горячая клавиша включена. Если она уже занята другой программой, зарегистрировать её не получится.' : 'Горячая клавиша отключена.');
                            },
                          ),
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Блокировать при сворачивании или уходе в фон'),
                            subtitle: Text('Windows: при скрытии окна в трей / Android: при уходе приложения в фон', style: theme.textTheme.labelSmall),
                            value: s.lockOnHide,
                            onChanged: (v) => controller.updateSettings((x) => x.lockOnHide = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // ---------------- Security ----------------
                  SectionCard(
                    title: 'Безопасность и доступ',
                    subtitle: 'Шифрование AES-256-GCM (файлы — блоками по 64 КиБ), ключ из пароля через Argon2id',
                    icon: Icons.shield_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SettingRow(
                          icon: Icons.password_rounded,
                          title: 'Мастер-пароль',
                          subtitle: 'Смена пароля переворачивает ключ шифрования. Старые резервные копии требуют прежний пароль.',
                          action: OutlinedButton.icon(onPressed: _working ? null : _changePassword, icon: const Icon(Icons.key_rounded, size: 17), label: const Text('Изменить пароль')),
                        ),
                        const Divider(height: 1),
                        _SettingRow(
                          icon: Icons.restore_page_outlined,
                          title: 'Код восстановления (24 слова BIP-39)',
                          subtitle: 'Позволяет задать новый мастер-пароль, если вы его забыли. Храните код отдельно от устройства.',
                          action: OutlinedButton.icon(onPressed: _working ? null : _regenerateRecoveryKey, icon: const Icon(Icons.autorenew_rounded, size: 17), label: const Text('Новый код')),
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(Icons.fingerprint_rounded, size: 22),
                          title: const Text('Вход по биометрии'),
                          subtitle: Text(
                            controller.biometricsAvailable
                                ? 'Отпечаток / лицо разблокируют ключ из системного хранилища. После смены пароля биометрия перепривязывается.'
                                : 'Биометрия недоступна на этом устройстве или не настроена в системе',
                            style: theme.textTheme.labelSmall,
                          ),
                          value: controller.biometricsEnabled,
                          onChanged: controller.biometricsAvailable && !_working ? _toggleBiometrics : null,
                        ),
                        const Divider(height: 1),
                        _SettingRow(
                          icon: Icons.emergency_rounded,
                          title: 'Экстренная блокировка (Panic Lock)',
                          subtitle: 'Немедленно закрывает базу, затирает ключи и временные файлы, скрывает окно${isDesktop ? ' (${_hotkeyLabel()})' : ''}.',
                          action: OutlinedButton.icon(
                            onPressed: _panicLock,
                            style: OutlinedButton.styleFrom(foregroundColor: DocRadarColors.trafficOverdue, side: BorderSide(color: DocRadarColors.trafficOverdue.withValues(alpha: 0.5))),
                            icon: const Icon(Icons.lock_rounded, size: 17),
                            label: const Text('Заблокировать'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---------------- Backups ----------------
                  SectionCard(
                    title: 'Резервные копии',
                    subtitle: 'Зашифрованные контейнеры .drbackup всего хранилища (база, файлы, настройки). Копия открывается только паролем хранилища.',
                    icon: Icons.backup_outlined,
                    trailing: FilledButton.tonalIcon(
                      onPressed: _working || controller.busy ? null : () => _createBackup(),
                      icon: const Icon(Icons.save_rounded, size: 17),
                      label: const Text('Создать копию'),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Icon(Icons.schedule_rounded, size: 15, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              s.lastBackupAt == null ? 'Резервные копии ещё не создавались.' : 'Последняя копия: ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(s.lastBackupAt!))}',
                              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 10),
                        if (_backups.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
                            child: Row(children: [
                              Icon(Icons.inventory_outlined, size: 20, color: theme.colorScheme.onSurfaceVariant),
                              const SizedBox(width: 10),
                              Expanded(child: Text('В папке хранилища пока нет резервных копий. Создайте первую кнопкой «Создать копию» — она появится в списке ниже и сохранится вне базы данных.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4))),
                            ]),
                          )
                        else
                          Container(
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7))),
                            child: Column(
                              children: [
                                for (var i = 0; i < _backups.length; i++) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(children: [
                                      SoftIcon(icon: Icons.archive_outlined, color: DocRadarColors.petrol, size: 34),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                          Text(_backups[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                                          Text('${formatBytes(_backups[i].sizeBytes)}${_backups[i].modifiedAt != null ? ' · ${formatDateTime(_backups[i].modifiedAt!)}' : ''}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                                        ]),
                                      ),
                                      IconButton(tooltip: 'Восстановить из этой копии', onPressed: _working || controller.busy ? null : () => _restoreLocal(_backups[i]), icon: const Icon(Icons.settings_backup_restore_rounded, size: 20)),
                                      IconButton(tooltip: 'Удалить копию', onPressed: _working || controller.busy ? null : () => _deleteBackup(_backups[i]), icon: Icon(Icons.delete_outline_rounded, size: 20, color: theme.colorScheme.error)),
                                    ]),
                                  ),
                                  if (i < _backups.length - 1) const Divider(height: 1),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          OutlinedButton.icon(
                            onPressed: _working || controller.busy ? null : _pickAndRestore,
                            icon: const Icon(Icons.settings_backup_restore_rounded, size: 17),
                            label: const Text('Восстановить из файла .drbackup…'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _working || controller.busy ? null : _pickIntoVault,
                            icon: const Icon(Icons.add_to_drive_outlined, size: 17),
                            label: const Text('Добавить копию в хранилище…'),
                          ),
                        ]),
                        const SizedBox(height: 10),
                        Text(
                          'Восстановление заменяет текущие данные содержимым копии. Перед заменой текущее хранилище автоматически перемещается в папку «vault.pre-restore-…» рядом — данные не удаляются молча. Перенесите .drbackup на другое устройство (Android) через кабель или локальную сеть и восстановите тем же паролем.',
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---------------- WebDAV ----------------
                  SectionCard(
                    title: 'WebDAV-хранилище (необязательно)',
                    subtitle: 'Ваши собственные облачные диски (Nextcloud, OwnCloud, Яндекс.Диск WebDAV и др.). Сервер DocRadar не используется; копии шифруются до отправки.',
                    icon: Icons.cloud_upload_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _davUrl,
                          decoration: const InputDecoration(labelText: 'Адрес WebDAV', hintText: 'https://cloud.example.com/remote.php/dav/files/user', prefixIcon: Icon(Icons.link_rounded, size: 18)),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: TextField(controller: _davUser, decoration: const InputDecoration(labelText: 'Логин', prefixIcon: Icon(Icons.person_outline_rounded, size: 18)))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _davPwd,
                              obscureText: true,
                              decoration: InputDecoration(labelText: _davPwdLoaded ? 'Пароль / токен приложения' : 'Пароль (загружается…)', prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18)),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: TextField(controller: _davFolder, decoration: const InputDecoration(labelText: 'Папка на сервере', prefixIcon: Icon(Icons.folder_outlined, size: 18)))),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 170,
                            child: DropdownButtonFormField<int>(
                              initialValue: const {3, 5, 7, 10, 14, 30}.contains(_davRetention) ? _davRetention : 7,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Хранить копий'),
                              items: const [
                                DropdownMenuItem(value: 3, child: Text('3 последние')),
                                DropdownMenuItem(value: 5, child: Text('5 последних')),
                                DropdownMenuItem(value: 7, child: Text('7 последних')),
                                DropdownMenuItem(value: 10, child: Text('10 последних')),
                                DropdownMenuItem(value: 14, child: Text('14 последних')),
                                DropdownMenuItem(value: 30, child: Text('30 последних')),
                              ],
                              onChanged: (v) => setState(() => _davRetention = v ?? 7),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          OutlinedButton.icon(onPressed: _working || controller.busy ? null : () => _saveWebDav(test: true), icon: const Icon(Icons.wifi_tethering_rounded, size: 17), label: const Text('Проверить подключение')),
                          OutlinedButton.icon(onPressed: _working || controller.busy ? null : () => _saveWebDav(), icon: const Icon(Icons.save_outlined, size: 17), label: const Text('Сохранить параметры')),
                          FilledButton.tonalIcon(
                            onPressed: _working || controller.busy ? null : _saveAndUpload,
                            icon: const Icon(Icons.cloud_upload_rounded, size: 17),
                            label: const Text('Копия + загрузка в WebDAV'),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        Text('Пароль WebDAV не сохраняется в файлах настроек: он записывается в системное защищённое хранилище ключей. Старые копии сверх лимита удаляются из папки автоматически.', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---------------- Device & vault ----------------
                  SectionCard(
                    title: 'Устройство и хранилище',
                    icon: Icons.memory_rounded,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Expanded(
                            child: TextField(
                              controller: _deviceName,
                              maxLength: 48,
                              decoration: const InputDecoration(labelText: 'Имя этого устройства', helperText: 'Отображается в синхронизации и заголовке.', prefixIcon: Icon(Icons.devices_other_rounded, size: 18)),
                              onSubmitted: (_) => _saveDeviceName(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: FilledButton.tonalIcon(onPressed: _working ? null : _saveDeviceName, icon: const Icon(Icons.check_rounded, size: 17), label: const Text('Сохранить')),
                          ),
                        ]),
                        const Divider(height: 1),
                        const SizedBox(height: 6),
                        InfoRow(label: 'Идентификатор устройства', value: controller.device.id, icon: Icons.tag_rounded),
                        InfoRow(label: 'Платформа', value: controller.device.platform, icon: Icons.devices_rounded),
                        InfoRow(label: 'Идентификатор хранилища', value: controller.vault.vaultId, icon: Icons.fingerprint_rounded),
                        InfoRow(label: 'Версия схемы данных', value: '${controller.vault.meta?.schemaVersion ?? 1}', icon: Icons.account_tree_outlined),
                        InfoRow(label: 'Расположение хранилища', value: controller.vaultDir.path, icon: Icons.folder_special_outlined),
                        InfoRow(label: 'Документов в реестре', value: '${controller.activeViews.length} (входящих: ${controller.inboxViews.length}, досье: ${controller.dossiers.length})', icon: Icons.inventory_2_outlined),
                        InfoRow(label: 'Порт синхронизации', value: '${s.syncPort}', icon: Icons.lan_outlined),
                        const Divider(height: 1),
                        const SizedBox(height: 6),
                        InfoRow(label: 'Распознавание текста (OCR)', value: controller.ocrEngineAvailable ? 'Движок доступен: текстовый слой PDF + Tesseract (rus, eng)' : 'Tesseract для изображений недоступен на этом устройстве; текстовый слой PDF распознаётся', icon: Icons.document_scanner_outlined),
                        InfoRow(label: 'Режим работы', value: 'Полностью офлайн: без облачных сервисов, телеметрии и внешних API', icon: Icons.lock_outline_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Text('DocRadar · OpenCode Edition · v3.0 · локальное зашифрованное хранилище документов', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  String _hotkeyLabel() => 'Ctrl+Shift+L';
}

class _SettingsMessage extends StatelessWidget {
  const _SettingsMessage({required this.text, required this.isError, required this.onClose});
  final String text;
  final bool isError;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError ? DocRadarColors.trafficOverdue : DocRadarColors.trafficOk;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 18, color: color)),
        const SizedBox(width: 8),
        Expanded(child: SelectableText(text, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600, height: 1.4))),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'Скрыть', onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 17)),
      ]),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.icon, required this.title, required this.subtitle, required this.action});
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(width: 14),
              Flexible(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
                ]),
              ),
            ],
          ),
          action,
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Dialogs
// -----------------------------------------------------------------------------

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _show = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Изменение мастер-пароля'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Пароль шифрует ключ хранилища (KEK через Argon2id). После смены отпечаток ключа и код восстановления пересчитываются; ранее созданные резервные копии по-прежнему требуют прежний пароль.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
              const SizedBox(height: 14),
              TextField(
                controller: _current,
                obscureText: !_show,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Текущий пароль *', prefixIcon: Icon(Icons.lock_outline_rounded, size: 18)),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _next,
                obscureText: !_show,
                decoration: InputDecoration(labelText: 'Новый пароль *', helperText: 'Не менее 8 символов; лучше 12+ или длинная фраза', prefixIcon: const Icon(Icons.password_rounded, size: 18), suffixIcon: IconButton(tooltip: _show ? 'Скрыть пароли' : 'Показать пароли', onPressed: () => setState(() => _show = !_show), icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18))),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _confirm,
                obscureText: !_show,
                decoration: const InputDecoration(labelText: 'Повторите новый пароль *', prefixIcon: Icon(Icons.check_circle_outline_rounded, size: 18)),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _submit(),
              ),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 13))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton.icon(onPressed: _submit, icon: const Icon(Icons.key_rounded, size: 18), label: const Text('Изменить пароль')),
      ],
    );
  }

  void _submit() {
    final cur = _current.text;
    final next = _next.text;
    if (cur.isEmpty) {
      setState(() => _error = 'Введите текущий пароль.');
      return;
    }
    if (next.length < 8) {
      setState(() => _error = 'Новый пароль должен содержать не менее 8 символов.');
      return;
    }
    if (next != _confirm.text) {
      setState(() => _error = 'Новый пароль и подтверждение не совпадают.');
      return;
    }
    if (next == cur) {
      setState(() => _error = 'Новый пароль совпадает с текущим.');
      return;
    }
    Navigator.of(context).pop((current: cur, next: next));
  }
}

class _RecoveryKeyDialog extends StatefulWidget {
  const _RecoveryKeyDialog({required this.keyValue});
  final String keyValue;

  @override
  State<_RecoveryKeyDialog> createState() => _RecoveryKeyDialogState();
}

class _RecoveryKeyDialogState extends State<_RecoveryKeyDialog> {
  bool _copied = false;
  bool _saved = false;

  Future<void> _save() async {
    final ok = await saveBytesInteractive(
      fileName: 'DocRadar-recovery-key.txt',
      bytes: Uint8List.fromList(utf8.encode('DocRadar — код восстановления\n\n${widget.keyValue}\n\nХраните этот файл отдельно от устройства: тот, кто получит код и доступ к файлам хранилища, сможет расшифровать данные.\n')),
      mimeType: 'text/plain',
      dialogTitle: 'Сохранить код восстановления в файл',
    );
    if (ok && mounted) setState(() => _saved = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = widget.keyValue.split(RegExp(r'\s+'));
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.key_rounded, color: DocRadarColors.trafficWarning),
        const SizedBox(width: 8),
        const Expanded(child: Text('Новый код восстановления')),
      ]),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12), border: Border.all(color: theme.colorScheme.outlineVariant)),
                child: SelectableText(widget.keyValue, style: theme.textTheme.titleMedium?.copyWith(fontFamily: 'DocRadarMono', height: 1.7, letterSpacing: 0.3, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 10),
              Text('Код состоит из ${words.length} слов${words.length == 24 ? '' : ''}. Запишите его на бумагу или сохраните в менеджере паролей. Прежний код восстановления больше не действует.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: widget.keyValue));
                    if (mounted) setState(() => _copied = true);
                  },
                  icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 17),
                  label: Text(_copied ? 'Скопировано' : 'Копировать'),
                ),
                OutlinedButton.icon(
                  onPressed: _save,
                  icon: Icon(_saved ? Icons.check_rounded : Icons.download_rounded, size: 17),
                  label: Text(_saved ? 'Файл сохранён' : 'Сохранить в файл…'),
                ),
              ]),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Я сохранил код'),
        ),
      ],
    );
  }
}

class _BackupPasswordDialog extends StatefulWidget {
  const _BackupPasswordDialog({required this.fileName});
  final String fileName;

  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final _pwd = TextEditingController();
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _pwd.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Пароль резервной копии'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Введите мастер-пароль, действовавший на момент создания копии «${widget.fileName}». Он нужен, чтобы расшифровать контейнер .drbackup.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 12),
            TextField(
              controller: _pwd,
              obscureText: !_show,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Мастер-пароль *',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                suffixIcon: IconButton(tooltip: _show ? 'Скрыть' : 'Показать', onPressed: () => setState(() => _show = !_show), icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18)),
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 13))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        FilledButton.icon(onPressed: _submit, icon: const Icon(Icons.restore_rounded, size: 18), label: const Text('Восстановить')),
      ],
    );
  }

  void _submit() {
    if (_pwd.text.isEmpty) {
      setState(() => _error = 'Введите пароль.');
      return;
    }
    Navigator.of(context).pop(_pwd.text);
  }
}
