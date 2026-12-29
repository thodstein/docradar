import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/app_version.dart';
import '../../core/database/app_database.dart';
import '../../core/ocr/ocr_options.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../services/backup_service.dart';
import '../../services/desktop_service.dart';
import '../../services/update_service.dart';
import '../../services/vault_health_service.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';
import '../widgets/step_up_auth.dart';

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
  final _watchFolder = TextEditingController();
  final _updateFolder = TextEditingController();
  final _updateMirror = TextEditingController();
  final _telegramChat = TextEditingController();
  final _telegramToken = TextEditingController();
  int _davRetention = 7;
  bool _davPwdLoaded = false;
  bool _telegramTokenLoaded = false;
  bool _initializedFromSettings = false;

  List<BackupFileInfo> _backups = const [];
  List<BackupFileInfo> _remoteBackups = const [];
  List<BackupVerifyResult> _backupVerify = const [];
  bool _remoteBusy = false;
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
      _watchFolder.text = s.watchFolderPath;
      _updateFolder.text = s.autoUpdateFolder;
      _updateMirror.text = s.autoUpdateMirrorUrl;
      _telegramChat.text = s.telegramChatId;
      // ignore: discarded_futures
      _loadDavPassword();
      // ignore: discarded_futures
      _loadTelegramToken();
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
    _watchFolder.dispose();
    _updateFolder.dispose();
    _updateMirror.dispose();
    _telegramChat.dispose();
    _telegramToken.dispose();
    super.dispose();
  }

  Future<void> _loadTelegramToken() async {
    try {
      final token = await AppScope.read(context).telegramToken();
      if (!mounted) return;
      if (token.isNotEmpty) _telegramToken.text = token;
      setState(() => _telegramTokenLoaded = true);
    } catch (_) {
      if (mounted) setState(() => _telegramTokenLoaded = true);
    }
  }

  Future<void> _saveTelegramSettings({bool? enabledOverride}) async {
    final controller = AppScope.read(context);
    await controller.updateSettings((s) {
      if (enabledOverride != null) s.telegramEnabled = enabledOverride;
      s.telegramChatId = _telegramChat.text.trim();
    });
    await controller.saveTelegramToken(_telegramToken.text);
    if (mounted)
      _say('Настройки Telegram сохранены (токен — в защищённом хранилище ОС).');
  }

  Future<void> _sendTelegramTest() async {
    final controller = AppScope.read(context);
    await _saveTelegramSettings();
    if (!controller.settings.telegramEnabled) {
      _say('Сначала включите резервные уведомления Telegram.', error: true);
      return;
    }
    if (_telegramChat.text.trim().isEmpty ||
        _telegramToken.text.trim().isEmpty) {
      _say('Укажите Bot Token и Chat ID.', error: true);
      return;
    }
    final ok = await controller.sendTelegramTest();
    if (mounted) {
      _say(
        ok ? 'Тестовое сообщение отправлено в Telegram.' : 'Не удалось отправить тестовое сообщение. Проверьте токен, Chat ID и интернет на ПК.',
        error: !ok,
      );
    }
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

  Future<void> _loadRemoteBackups() async {
    final controller = AppScope.read(context);
    setState(() => _remoteBusy = true);
    try {
      final list = await controller.listWebDavBackups(
        url: _davUrl.text.trim().isEmpty ? null : _davUrl.text.trim(),
        user: _davUser.text.trim().isEmpty ? null : _davUser.text.trim(),
        password: _davPwd.text.isEmpty ? null : _davPwd.text,
        folder: _davFolder.text.trim().isEmpty ? null : _davFolder.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _remoteBackups = list;
        _remoteBusy = false;
      });
      _say(
        list.isEmpty
            ? 'На WebDAV-сервере пока нет резервных копий.'
            : 'Найдено копий на сервере: ${list.length}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _remoteBusy = false);
      _say(
        'Не удалось получить список копий с WebDAV: ${e.toString().replaceFirst('Exception: ', '')}',
        error: true,
      );
    }
  }

  Future<void> _restoreRemote(BackupFileInfo info) async {
    final controller = AppScope.read(context);
    final ok = await confirmAction(
      context,
      title: 'Скачать и восстановить копию с WebDAV?',
      message:
          'Копия «${info.name}» (${formatBytes(info.sizeBytes)}) будет скачана с вашего WebDAV-сервера и развёрнута в текущем хранилище. Текущая версия сохранится рядом в папке .pre-restore.',
      confirmLabel: 'Скачать и восстановить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _guard(() async {
      try {
        final file = await controller.downloadWebDavBackup(
          info,
          url: _davUrl.text.trim().isEmpty ? null : _davUrl.text.trim(),
          user: _davUser.text.trim().isEmpty ? null : _davUser.text.trim(),
          password: _davPwd.text.isEmpty ? null : _davPwd.text,
          folder: _davFolder.text.trim().isEmpty
              ? null
              : _davFolder.text.trim(),
        );
        await _restoreFromFile(file, info.name);
        await _loadBackups();
      } catch (e) {
        _say(e.toString().replaceFirst('Exception: ', ''), error: true);
      }
    });
  }

  Future<void> _loadBackups() async {
    final controller = AppScope.read(context);
    try {
      final list = controller.backupService.listLocalBackups(
        controller.vaultDir,
      );
      if (mounted) setState(() => _backups = list);
    } catch (_) {
      if (mounted) setState(() => _backups = const []);
    }
  }

  Future<void> _verifyBackups() async {
    if (_working) return;
    final controller = AppScope.read(context);
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      final results = await controller.verifyLocalBackups();
      if (!mounted) return;
      setState(() => _backupVerify = results);
      if (results.isEmpty) {
        _say('Локальных резервных копий для проверки нет.', error: true);
      } else {
        final bad = results.where((r) => !r.ok).toList();
        _say(
          bad.isEmpty
              ? 'Проверено копий: ${results.length}, все целы (SHA-256 подтверждён).'
              : 'Проверено: ${results.length}, исправно: ${results.length - bad.length}, с ошибками: ${bad.length}: ${bad.map((b) => b.name).join(', ')}',
          error: bad.isNotEmpty,
        );
      }
    } catch (e) {
      _say('Ошибка проверки копий: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _runPendingOcr({bool onlyFailed = false}) async {
    if (_working) return;
    final controller = AppScope.read(context);
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      final summary = await controller.runPendingOcrQueue(
        onlyFailed: onlyFailed,
      );
      if (mounted) _say(summary.messageRu);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _probeOcrEngine() async {
    final controller = AppScope.read(context);
    try {
      final desc = await controller.ocrEngineDescription();
      if (mounted) {
        _say(desc);
      }
    } catch (_) {
      if (mounted) {
        _say('Не удалось проверить движок OCR.', error: true);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Offline auto-update & calendar update
  // ---------------------------------------------------------------------------

  Future<void> _pickUpdateFolder() async {
    try {
      final dir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Выберите папку с обновлениями DocRadar (docradar_update.json + пакет)',
        initialDirectory: _updateFolder.text.trim().isEmpty
            ? null
            : _updateFolder.text.trim(),
      );
      if (dir == null || !mounted) return;
      _updateFolder.text = dir;
      final controller = AppScope.read(context);
      await controller.updateSettings((s) {
        s.autoUpdateFolder = dir;
        s.autoUpdateEnabled = true;
      });
      await _checkUpdates();
    } catch (e) {
      _say('Не удалось выбрать папку обновлений: $e', error: true);
    }
  }

  Future<void> _saveUpdateFolder() async {
    final cleaned = normalizeUpdatePath(_updateFolder.text);
    _updateFolder.text = cleaned;
    final controller = AppScope.read(context);
    await controller.updateSettings((s) => s.autoUpdateFolder = cleaned);
    _say(
      cleaned.isEmpty
          ? 'Папка обновлений по умолчанию: ${controller.updateFolder.path}'
          : 'Папка обновлений сохранена: $cleaned',
    );
  }

  Future<void> _installUpdateFromFile() async {
    if (_working) return;
    final controller = AppScope.read(context);
    final isAndroid = !kIsWeb && Platform.isAndroid;
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: isAndroid ? const ['apk'] : const ['zip'],
        dialogTitle: isAndroid
            ? 'Выберите APK обновления DocRadar'
            : 'Выберите ZIP-архив обновления DocRadar',
      );
      if (picked.isEmpty || !mounted) return;
      final pf = picked.first;
      File? file;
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
      setState(() {
        _working = true;
        _message = null;
      });
      final res = await controller.prepareLocalUpdateFile(file);
      if (tempCopy != null && tempCopy.existsSync()) {
        try {
          tempCopy.deleteSync();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _working = false);
      if (!res.hasUpdate) {
        _say(res.message, error: true);
        return;
      }
      await _installUpdate();
    } catch (e) {
      if (mounted) {
        setState(() => _working = false);
        _say('Не удалось выбрать файл обновления: $e', error: true);
      }
    }
  }

  Future<void> _saveUpdateMirror() async {
    final raw = _updateMirror.text.trim();
    final uri = Uri.tryParse(raw);
    if (raw.isNotEmpty &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        !_isValidMirrorUrl(uri)) {
      _say(
        'Зеркало должно использовать HTTPS (HTTP допустим только для localhost).',
        error: true,
      );
      return;
    }
    final controller = AppScope.read(context);
    await controller.updateSettings((s) => s.autoUpdateMirrorUrl = raw);
    _say(
      raw.isEmpty
          ? 'Резервное зеркало не задано.'
          : 'Резервное зеркало сохранено: $raw',
    );
  }

  bool _isValidMirrorUrl(Uri uri) {
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) {
      return false;
    }
    if (uri.scheme == 'https') return true;
    final host = uri.host.toLowerCase();
    return uri.scheme == 'http' &&
        (host == 'localhost' || host == '127.0.0.1' || host == '::1');
  }

  Future<void> _checkUpdates() async {
    if (_working) return;
    final controller = AppScope.read(context);
    final cleanedFolder = normalizeUpdatePath(_updateFolder.text);
    _updateFolder.text = cleanedFolder;
    final rawMirror = normalizeUpdatePath(_updateMirror.text);
    _updateMirror.text = rawMirror;
    final mirrorUri = Uri.tryParse(rawMirror);
    final validMirror =
        rawMirror.isEmpty ||
        mirrorUri == null ||
        !(mirrorUri.scheme == 'http' || mirrorUri.scheme == 'https') ||
        _isValidMirrorUrl(mirrorUri);
    await controller.updateSettings((s) {
      s.autoUpdateFolder = cleanedFolder;
      if (validMirror) s.autoUpdateMirrorUrl = rawMirror;
    });
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      final res = await controller.checkForUpdates();
      if (!mounted) return;
      final isError =
          res.status != UpdateCheckStatus.updateAvailable &&
          res.status != UpdateCheckStatus.upToDate &&
          res.status != UpdateCheckStatus.noManifest;
      _say(res.message, error: isError);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _installUpdate() async {
    final controller = AppScope.read(context);
    final cand = controller.availableUpdate;
    if (cand == null) return;
    final ok = await confirmAction(
      context,
      title: 'Установить обновление ${cand.version}?',
      message: Platform.isWindows
          ? 'Проверенный пакет ${cand.spec.fileName} будет применён: DocRadar закроет хранилище, завершит работу, обновит файлы и запустится заново. Данные хранилища и резервные копии не затрагиваются.'
          : Platform.isAndroid
          ? 'Проверенный APK ${cand.spec.fileName} будет передан системному установщику Android. Потребуется подтвердить установку; при первой установке разрешите DocRadar установку из неизвестных источников.'
          : 'Установка обновлений поддерживается только на Windows и Android.',
      confirmLabel: 'Установить',
    );
    if (!ok || !mounted) return;
    await _guard(() async {
      final res = await controller.installAvailableUpdate();
      _say(res.message, error: !res.ok);
    });
  }

  Future<void> _importCalendar() async {
    if (_working) return;
    final controller = AppScope.read(context);
    final picked = await pickAndReadFile(
      dialogTitle: 'Выберите файл производственного календаря (JSON)',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null || !mounted) return;
    File? scratch;
    try {
      scratch = await writeScratchFile(picked.$1, picked.$2);
      final err = await controller.importCalendarUpdate(scratch);
      _say(
        err ?? 'Производственный календарь обновлён. Файл calendar_update.json сохранён в папке приложения и будет загружаться автоматически.',
      );
    } finally {
      try {
        if (scratch != null && scratch.existsSync()) await scratch.delete();
      } catch (_) {}
    }
  }

  void _say(String? text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  Future<bool> _guard(Future<void> Function() run) async {
    if (_working) return false;
    setState(() {
      _working = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      await run();
      return !_messageIsError;
    } catch (e) {
      _say('Ошибка: $e', error: true);
      return false;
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

  Future<void> _setAccent(String accent) async {
    final controller = AppScope.read(context);
    await controller.updateSettings((s) => s.themeAccent = accent);
  }

  Future<void> _setDensity(String density) async {
    final controller = AppScope.read(context);
    await controller.updateSettings((s) => s.themeDensity = density);
  }

  Future<void> _setHighContrast(bool value) async {
    final controller = AppScope.read(context);
    await controller.updateSettings((s) => s.highContrast = value);
  }

  Future<void> _pickWatchFolder() async {
    try {
      final dir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Выберите папку для отслеживания сканов',
        initialDirectory: _watchFolder.text.trim().isEmpty
            ? null
            : _watchFolder.text.trim(),
      );
      if (dir == null || !mounted) return;
      _watchFolder.text = dir;
      await _saveWatchFolder();
    } catch (e) {
      _say('Не удалось выбрать папку: $e', error: true);
    }
  }

  Future<void> _saveWatchFolder() async {
    final controller = AppScope.read(context);
    final path = _watchFolder.text.trim();
    if (path.isNotEmpty && !Directory(path).existsSync()) {
      _say('Указанная папка не существует.', error: true);
      return;
    }
    await controller.updateSettings((s) {
      s.watchFolderPath = path;
      if (path.isEmpty) s.watchFolderEnabled = false;
    });
    _say(
      path.isEmpty
          ? 'Папка отслеживания очищена.'
          : 'Папка отслеживания сохранена.',
    );
  }

  Future<String?> _textPrompt({
    required String title,
    required String label,
    String initial = '',
    bool obscure = false,
    String confirmLabel = 'Сохранить',
  }) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            obscureText: obscure,
            maxLength: obscure ? 12 : 60,
            decoration: InputDecoration(labelText: label),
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
            child: Text(confirmLabel),
          ),
        ],
      ),
    ).whenComplete(ctrl.dispose);
  }

  Future<void> _createWorkspace() async {
    final name = await _textPrompt(
      title: 'Новая папка (пространство)',
      label: 'Название',
      confirmLabel: 'Создать',
    );
    if (name == null || name.isEmpty) return;
    await _guard(() async {
      final controller = AppScope.read(context);
      await controller.repo.createWorkspace(name);
      await controller.refresh();
      _say('Пространство «$name» создано.');
    });
  }

  Future<void> _renameWorkspace(Workspace w) async {
    final name = await _textPrompt(
      title: 'Переименовать пространство',
      label: 'Название',
      initial: w.name,
    );
    if (name == null || name.isEmpty) return;
    await _guard(() async {
      final controller = AppScope.read(context);
      await controller.repo.updateWorkspace(w.id, name: name);
      await controller.refresh();
      _say('Пространство переименовано.');
    });
  }

  Future<void> _deleteWorkspace(Workspace w) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить пространство «${w.name}»?',
      message: 'Пространство удалится, только если в нём нет документов. Документы и их папки останутся в других пространствах.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _guard(() async {
      final controller = AppScope.read(context);
      try {
        await controller.repo.softDeleteWorkspace(w.id);
        await controller.clearWorkspacePin(w.id);
        await controller.refresh();
        _say('Пространство «${w.name}» удалено.');
      } on StateError catch (e) {
        _say(e.message, error: true);
      }
    });
  }

  Future<void> _configurePrivateWorkspace(Workspace w) async {
    final controller = AppScope.read(context);
    if (w.isPrivate == 1) {
      // Turn privacy off (PIN is cleared).
      final ok = await confirmAction(
        context,
        title: 'Снять приватность с «${w.name}»?',
        message: 'PIN-код будет удалён, документы пространства снова станут видны в общем списке.',
        confirmLabel: 'Сделать открытым',
      );
      if (!ok || !mounted) return;
      await _guard(() async {
        await controller.setWorkspacePrivacy(w, isPrivate: false);
        _say('Пространство «${w.name}» теперь открытое.');
      });
      return;
    }
    final pin = await _textPrompt(
      title: 'Приватное пространство «${w.name}»',
      label: 'PIN-код (минимум 4 символа)',
      obscure: true,
      confirmLabel: 'Сделать приватным',
    );
    if (pin == null || !mounted) return;
    if (pin.isNotEmpty && pin.length < 4) {
      _say('PIN-код должен содержать не менее 4 символов.', error: true);
      return;
    }
    await _guard(() async {
      try {
        await controller.setWorkspacePrivacy(w, isPrivate: true, pin: pin);
        _say(
          'Пространство «${w.name}» скрыто. Для просмотра потребуется ${pin.isEmpty ? 'биометрия' : 'PIN-код'}.',
        );
      } on StateError catch (e) {
        _say(e.message, error: true);
      }
    });
  }

  Future<void> _changeWorkspacePin(Workspace w) async {
    final pin = await _textPrompt(
      title: 'PIN-код для «${w.name}»',
      label: 'Новый PIN-код',
      obscure: true,
    );
    if (pin == null) return;
    if (pin.length < 4) {
      _say('PIN-код должен содержать не менее 4 символов.', error: true);
      return;
    }
    await _guard(() async {
      final controller = AppScope.read(context);
      await controller.setWorkspacePin(w.id, pin);
      _say('PIN-код обновлён.');
    });
  }

  Future<void> _unlockWorkspace(Workspace w) async {
    final controller = AppScope.read(context);
    if (!controller.hasWorkspacePin(w.id)) {
      final err = await controller.unlockPrivateWorkspace(w.id);
      if (err != null && mounted) _say(err, error: true);
      return;
    }
    final pin = await _textPrompt(
      title: 'Открыть «${w.name}»',
      label: 'PIN-код',
      obscure: true,
      confirmLabel: 'Открыть',
    );
    if (pin == null || !mounted) return;
    final err = await controller.unlockPrivateWorkspace(w.id, pin: pin);
    if (err != null) {
      _say(err, error: true);
    } else {
      _say('Пространство «${w.name}» открыто до блокировки.');
    }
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
      final err = await controller.changeMasterPassword(
        result.current,
        result.next,
      );
      if (err == null) {
        _say(
          'Мастер-пароль изменён. Ключ шифрования перевёрнут новым паролем; резервные копии, созданные ранее, открываются старым паролем.',
        );
      } else {
        _say(err, error: true);
      }
    });
  }

  Future<void> _regenerateRecoveryKey() async {
    final verified = await requestStepUp(
      context,
      reason: 'Подтвердите личность, чтобы создать новый ключ восстановления',
      title: 'Новый код восстановления',
      message: 'Текущий код восстановления перестанет действовать. Сначала подтвердите биометрией или мастер-паролем.',
    );
    if (!verified || !mounted) return;
    final controller = AppScope.read(context);
    await _guard(() async {
      final key = await controller.regenerateRecoveryKey();
      if (key == null) {
        _say(
          controller.errorMessage ??
              'Не удалось создать новый код восстановления.',
          error: true,
        );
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
    if (enable) {
      final password = await requestMasterPassword(
        context,
        title: 'Включение входа по биометрии',
        message: 'Подтвердите текущий мастер-пароль. Ключ DEK будет завёрнут аппаратным ключом Android Keystore.',
        verify: false,
      );
      if (password == null || !mounted) return;
      await _guard(() async {
        final err = await controller.enableBiometrics(masterPassword: password);
        _say(err ?? 'Вход по биометрии включён.', error: err != null);
      });
      return;
    }
    await _guard(() async {
      await controller.disableBiometrics();
      _say('Вход по биометрии отключён.');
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

  Future<void> _createIncrementalBackup() async {
    final controller = AppScope.read(context);
    await _guard(() async {
      final result = await controller.createIncrementalBackupV2();
      if (result == null) {
        _say(
          controller.errorMessage ??
              'Не удалось создать инкрементальную копию.',
          error: true,
        );
      } else {
        _say(
          'Создана инкрементальная копия ${p.basename(result.file.path)}: новых блобов ${result.newBlobUuids.length} (всего в цепочке ${result.knownBlobUuids.length}).',
        );
      }
    });
  }

  Future<void> _pickAndRestoreIncremental() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['drbak'],
      dialogTitle: 'Выберите файлы цепочки .drbak (старые и новые)',
    );
    final files = <File>[
      for (final f in picked)
        if ((f.path ?? '').isNotEmpty && File(f.path!).existsSync())
          File(f.path!),
    ];
    if (files.isEmpty || !mounted) return;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _BackupPasswordDialog(
        fileName: 'цепочка .drbak (${files.length} файл.)',
      ),
    );
    if (password == null || !mounted) return;
    final controller = AppScope.read(context);
    await _guard(() async {
      final err = await controller.restoreIncrementalBackupChain(
        files,
        password,
      );
      if (err == null) {
        _say('Хранилище восстановлено из цепочки .drbak.');
      } else {
        _say(err, error: true);
      }
    });
  }

  Future<void> _createBackup({bool upload = false}) async {
    final controller = AppScope.read(context);
    await _guard(() async {
      final file = await controller.createBackup(uploadWebDav: upload);
      await _loadBackups();
      if (file == null) {
        _say(
          controller.errorMessage ?? 'Не удалось создать резервную копию.',
          error: true,
        );
      } else if (controller.errorMessage != null) {
        _say(
          'Копия создана локально (${p.basename(file.path)}), но загрузка в WebDAV не удалась: ${controller.errorMessage}',
          error: true,
        );
      } else {
        _say(
          'Резервная копия создана: ${p.basename(file.path)}${upload ? ' и загружена в WebDAV' : ''}.',
        );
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
        _say(
          'Хранилище восстановлено из копии «$displayName». Текущая версия хранилища сохранена рядом как резервная папка .pre-restore.',
        );
      } else {
        _say(err, error: true);
      }
    });
  }

  Future<void> _restoreLocal(BackupFileInfo info) async {
    final controller = AppScope.read(context);
    final file = File(
      p.join(controller.vaultDir.path, 'backups', p.basename(info.name)),
    );
    if (!file.existsSync()) {
      _say('Файл копии не найден.', error: true);
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'Восстановить хранилище из копии?',
      message:
          'Текущее хранилище будет заменено содержимым копии «${info.name}» от ${formatDateTime(info.modifiedAt ?? DateTime.now())}. Текущая версия не удаляется — она будет перемещена в папку с суффиксом .pre-restore.',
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
      message:
          'Файл «${info.name}» (${formatBytes(info.sizeBytes)}) будет удалён с диска.',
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

  Future<bool> _saveWebDav({bool test = false, bool quiet = false}) async {
    if (!_davPwdLoaded) {
      _say(
        'Пароль WebDAV ещё загружается — повторите через секунду.',
        error: true,
      );
      return false;
    }
    final controller = AppScope.read(context);
    final url = _davUrl.text.trim();
    final user = _davUser.text.trim();
    final folder = _davFolder.text.trim().isEmpty
        ? 'docradar-backups'
        : _davFolder.text.trim();
    final pwd = _davPwd.text;
    if (url.isNotEmpty &&
        !(url.startsWith('https://') || url.startsWith('http://'))) {
      _say(
        'Адрес WebDAV должен начинаться с https:// или http://',
        error: true,
      );
      return false;
    }
    if (controller.isPortable &&
        url.isNotEmpty &&
        !url.startsWith('https://')) {
      _say(
        'В Portable-режиме используйте WebDAV по HTTPS (порт 443): корпоративные файрволы обычно пропускают только его.',
        error: true,
      );
      return false;
    }
    return _guard(() async {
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
          _say(
            'Для проверки заполните адрес, логин и пароль WebDAV.',
            error: true,
          );
          return;
        }
        final ok = await controller.backupService.testWebDav(
          url: url,
          user: user,
          password: pwd,
        );
        _say(
          ok
              ? 'Соединение с WebDAV установлено, папка доступна для записи. Параметры сохранены.'
              : 'Не удалось подключиться к WebDAV. Проверьте адрес, логин, пароль и доступность сервера. Параметры сохранены.',
          error: !ok,
        );
      } else if (!quiet) {
        _say(
          'Параметры WebDAV сохранены. Пароль хранится в системном хранилище ключей (Keychain / Credential Manager / Keystore), а не в настройках.',
        );
      }
    });
  }

  Future<void> _saveAndUpload() async {
    if (_davUrl.text.trim().isEmpty) {
      _say(
        'Укажите адрес WebDAV перед загрузкой резервной копии.',
        error: true,
      );
      return;
    }
    final ok = await _saveWebDav(quiet: true);
    if (!mounted || !ok) return;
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

    return LayoutBuilder(
      builder: (context, constraints) {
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
                      _SettingsMessage(
                        text: _message!,
                        isError: _messageIsError,
                        onClose: () => setState(() {
                          _message = null;
                          _messageIsError = false;
                        }),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (controller.busy) ...[
                      BusyStrip(
                        busy: true,
                        label: controller.busyLabel.isEmpty
                            ? 'Выполняется операция…'
                            : controller.busyLabel,
                        progress: controller.progress,
                      ),
                      const SizedBox(height: 10),
                    ],

                    // ---------------- Appearance ----------------
                    SectionCard(
                      title: 'Внешний вид',
                      icon: Icons.palette_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Тема оформления',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              const modes = [
                                (
                                  'system',
                                  Icons.brightness_auto_rounded,
                                  'Как в системе',
                                ),
                                ('light', Icons.light_mode_outlined, 'Светлая'),
                                ('dark', Icons.dark_mode_outlined, 'Тёмная'),
                              ];
                              if (constraints.maxWidth < 430) {
                                return Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final m in modes)
                                      ChoiceChip(
                                        selected: s.themeMode == m.$1,
                                        avatar: Icon(m.$2, size: 16),
                                        label: Text(m.$3),
                                        onSelected: (_) => _setTheme(m.$1),
                                      ),
                                  ],
                                );
                              }
                              return SegmentedButton<String>(
                                showSelectedIcon: false,
                                segments: [
                                  for (final m in modes)
                                    ButtonSegment(
                                      value: m.$1,
                                      icon: Icon(m.$2, size: 18),
                                      label: Text(m.$3),
                                    ),
                                ],
                                selected: {s.themeMode},
                                onSelectionChanged: (sel) =>
                                    _setTheme(sel.first),
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Тема применяется сразу и сохраняется локально рядом с хранилищем.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Divider(height: 1),
                          const SizedBox(height: 14),
                          Text(
                            'Акцентный цвет',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final accent in DocRadarTheme.accents)
                                Tooltip(
                                  message: accent.description,
                                  child: ChoiceChip(
                                    selected:
                                        DocRadarTheme.accentById(s.themeAccent)
                                            .id ==
                                        accent.id,
                                    onSelected: (_) => _setAccent(accent.id),
                                    avatar: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: accent.swatch,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: theme
                                              .colorScheme
                                              .surfaceContainerLowest,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    label: Text(accent.label),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Плотность интерфейса',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final density in DocRadarTheme.densities)
                                ChoiceChip(
                                  selected:
                                      DocRadarTheme.densityById(s.themeDensity)
                                          .id ==
                                      density.id,
                                  onSelected: (_) => _setDensity(density.id),
                                  label: Text(density.label),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Повышенный контраст'),
                            subtitle: Text(
                              'Более тёмные границы и контрастный текст — для работы при ярком свете и слабом зрении',
                              style: theme.textTheme.labelSmall,
                            ),
                            value: s.highContrast,
                            onChanged: _setHighContrast,
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant
                                    .withValues(alpha: 0.7),
                              ),
                            ),
                            child: Row(
                              children: [
                                SoftIcon(
                                  icon: Icons.radar_rounded,
                                  color: theme.colorScheme.primary,
                                  size: 40,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Предпросмотр акцента',
                                        style: theme.textTheme.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Кнопки, ссылки, активные пункты меню и выбранные элементы используют этот цвет.',
                                        style: theme.textTheme.labelSmall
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
                                const SizedBox(width: 8),
                                FilledButton(
                                  onPressed: null,
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 36),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  child: const Text('Пример'),
                                ),
                              ],
                            ),
                          ),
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
                            onChanged: (v) => controller.updateSettings(
                              (x) => x.notificationsEnabled = v,
                              reschedule: true,
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Скрывать названия в уведомлениях',
                            ),
                            subtitle: Text(
                              'На экране блокировки и в шторке — «Документ без названия» и только тип/срок; нажатие открывает нужный документ.',
                              style: theme.textTheme.labelSmall,
                            ),
                            value: s.hideNotificationTitles,
                            onChanged: s.notificationsEnabled
                                ? (v) => controller.updateSettings(
                                    (x) => x.hideNotificationTitles = v,
                                    reschedule: true,
                                  )
                                : null,
                          ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text('Напоминать заранее'),
                                      Text(
                                        'Основное напоминание за N дней до срока; критические срабатывают по светофору',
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
                                const SizedBox(width: 12),
                                DropdownButton<int>(
                                  value:
                                      const {
                                        1,
                                        2,
                                        3,
                                        5,
                                        7,
                                        10,
                                        14,
                                        30,
                                      }.contains(s.reminderDaysBefore)
                                      ? s.reminderDaysBefore
                                      : 3,
                                  items: const [
                                    DropdownMenuItem(
                                      value: 1,
                                      child: Text('за 1 день'),
                                    ),
                                    DropdownMenuItem(
                                      value: 2,
                                      child: Text('за 2 дня'),
                                    ),
                                    DropdownMenuItem(
                                      value: 3,
                                      child: Text('за 3 дня'),
                                    ),
                                    DropdownMenuItem(
                                      value: 5,
                                      child: Text('за 5 дней'),
                                    ),
                                    DropdownMenuItem(
                                      value: 7,
                                      child: Text('за 7 дней'),
                                    ),
                                    DropdownMenuItem(
                                      value: 10,
                                      child: Text('за 10 дней'),
                                    ),
                                    DropdownMenuItem(
                                      value: 14,
                                      child: Text('за 14 дней'),
                                    ),
                                    DropdownMenuItem(
                                      value: 30,
                                      child: Text('за 30 дней'),
                                    ),
                                  ],
                                  onChanged: s.notificationsEnabled
                                      ? (v) => controller.updateSettings(
                                          (x) => x.reminderDaysBefore = v ?? 3,
                                          reschedule: true,
                                        )
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Ежедневная сводка'),
                            subtitle: Text(
                              'Одно уведомление в день с ближайшими сроками',
                              style: theme.textTheme.labelSmall,
                            ),
                            value: s.dailyDigestEnabled,
                            onChanged: s.notificationsEnabled
                                ? (v) => controller.updateSettings(
                                    (x) => x.dailyDigestEnabled = v,
                                    reschedule: true,
                                  )
                                : null,
                          ),
                          if (s.dailyDigestEnabled)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  const Expanded(child: Text('Время сводки')),
                                  DropdownButton<int>(
                                    value: s.digestHour.clamp(0, 23),
                                    items: [
                                      for (var h = 0; h < 24; h++)
                                        DropdownMenuItem(
                                          value: h,
                                          child: Text('${twoDigits(h)}:00'),
                                        ),
                                    ],
                                    onChanged: s.notificationsEnabled
                                        ? (v) => controller.updateSettings(
                                            (x) => x.digestHour = v ?? 9,
                                            reschedule: true,
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Тихие часы'),
                            subtitle: Text(
                              'Не будить ночью: уведомления в этом интервале переносятся на его окончание',
                              style: theme.textTheme.labelSmall,
                            ),
                            value: s.quietHoursEnabled,
                            onChanged: (v) => controller.updateSettings(
                              (x) => x.quietHoursEnabled = v,
                              reschedule: true,
                            ),
                          ),
                          if (s.quietHoursEnabled)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'С ${twoDigits(s.quietStartHour.clamp(0, 23))}:00 до ${twoDigits(s.quietEndHour.clamp(0, 23))}:00',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                  DropdownButton<int>(
                                    value: s.quietStartHour.clamp(0, 23),
                                    items: [
                                      for (var h = 0; h < 24; h++)
                                        DropdownMenuItem(
                                          value: h,
                                          child: Text('с ${twoDigits(h)}:00'),
                                        ),
                                    ],
                                    onChanged: (v) => controller.updateSettings(
                                      (x) => x.quietStartHour = v ?? 23,
                                      reschedule: true,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  DropdownButton<int>(
                                    value: s.quietEndHour.clamp(0, 23),
                                    items: [
                                      for (var h = 0; h < 24; h++)
                                        DropdownMenuItem(
                                          value: h,
                                          child: Text('до ${twoDigits(h)}:00'),
                                        ),
                                    ],
                                    onChanged: (v) => controller.updateSettings(
                                      (x) => x.quietEndHour = v ?? 8,
                                      reschedule: true,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Проверьте, что уведомления разрешены в системе: Windows — «Параметры → Система → Уведомления», Android — «Настройки → Приложения → DocRadar → Уведомления».',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    await controller.sendTestNotification();
                                    _say(
                                      'Тестовое уведомление отправлено. Если оно не появилось — проверьте системные разрешения.',
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.notifications_none_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('Проверить'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ---------------- Telegram backup alerts ----------------
                    if (isDesktop) ...[
                      SectionCard(
                        title: 'Telegram (резервные уведомления, только ПК)',
                        subtitle: 'Выключено по умолчанию. Отправляется только короткий обезличенный текст: категория и сколько дней осталось. Номера документов, OCR-текст и файлы не передаются.',
                        icon: Icons.send_rounded,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Отправлять сводку и критические алерты в Telegram',
                              ),
                              subtitle: Text(
                                'По расписанию Daily Digest и при сроках ≤ 3 дней. Bot Token хранится в защищённом хранилище ОС, не в settings.json.',
                                style: theme.textTheme.labelSmall,
                              ),
                              value: s.telegramEnabled,
                              onChanged: _working
                                  ? null
                                  : (v) => _saveTelegramSettings(
                                      enabledOverride: v,
                                    ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _telegramChat,
                              enabled: !_working,
                              decoration: const InputDecoration(
                                labelText: 'Chat ID личного Telegram-бота',
                                prefixIcon: Icon(
                                  Icons.chat_bubble_outline_rounded,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _telegramToken,
                              obscureText: true,
                              enabled: !_working && _telegramTokenLoaded,
                              decoration: const InputDecoration(
                                labelText: 'Bot Token (@BotFather)',
                                prefixIcon: Icon(Icons.key_outlined),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _working
                                      ? null
                                      : () => _saveTelegramSettings(),
                                  icon: const Icon(
                                    Icons.save_outlined,
                                    size: 17,
                                  ),
                                  label: const Text('Сохранить'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _working
                                      ? null
                                      : _sendTelegramTest,
                                  icon: const Icon(
                                    Icons.send_outlined,
                                    size: 17,
                                  ),
                                  label: const Text('Отправить тест'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // ---------------- Desktop ----------------
                    if (isDesktop) ...[
                      SectionCard(
                        title:
                            'Рабочий стол${Platform.isWindows ? ' (Windows)' : ''}',
                        subtitle: 'Иконка в трее, автозапуск и горячая клавиша экстренной блокировки',
                        icon: Icons.desktop_windows_outlined,
                        child: Column(
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Иконка в системном трее'),
                              subtitle: Text(
                                desktop.trayReady
                                    ? 'Иконка активна: меню «Показать», «Заблокировать», «Синхронизировать»'
                                    : 'Иконка появится после включения (нужен перезапуск, если не отобразилась)',
                                style: theme.textTheme.labelSmall,
                              ),
                              value: s.trayEnabled,
                              onChanged: (v) async {
                                await controller.updateSettings(
                                  (x) => x.trayEnabled = v,
                                );
                                await controller.applyDesktopSettings();
                              },
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Сворачивать в трей при закрытии окна',
                              ),
                              subtitle: Text(
                                'Закрытие окна не завершает программу и не стирает ключи доступа',
                                style: theme.textTheme.labelSmall,
                              ),
                              value: s.minimizeToTray,
                              onChanged: s.trayEnabled
                                  ? (v) async {
                                      await controller.updateSettings(
                                        (x) => x.minimizeToTray = v,
                                      );
                                      await controller.applyDesktopSettings();
                                    }
                                  : null,
                            ),
                            if (desktop.autostartSupported) ...[
                              const Divider(height: 1),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Запускать при входе в Windows',
                                ),
                                subtitle: Text(
                                  'Запись в HKCU\\…\\Run (без прав администратора). DocRadar запустится в заблокированном виде.',
                                  style: theme.textTheme.labelSmall,
                                ),
                                value: s.autostart,
                                onChanged: (v) async {
                                  await controller.updateSettings(
                                    (x) => x.autostart = v,
                                  );
                                  await controller.unlockAdmin();
                                  _say(
                                    desktop.autostartEnabled == v
                                        ? (v
                                              ? 'Автозапуск включён.'
                                              : 'Автозапуск отключён.')
                                        : 'Не удалось изменить автозапуск — проверьте реестр пользователя.',
                                    error: desktop.autostartEnabled != v,
                                  );
                                },
                              ),
                            ],
                            const Divider(height: 1),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Горячая клавиша экстренной блокировки',
                              ),
                              subtitle: Text(
                                '${_hotkeyLabel()} — мгновенно скрывает окно, затирает ключи и временные файлы${desktop.hotkeyRegistered ? ' · клавиша зарегистрирована' : ''}',
                                style: theme.textTheme.labelSmall,
                              ),
                              value: s.panicHotkeyEnabled,
                              onChanged: (v) async {
                                await controller.updateSettings(
                                  (x) => x.panicHotkeyEnabled = v,
                                );
                                await controller.applyDesktopSettings();
                                _say(
                                  v
                                      ? 'Горячая клавиша включена. Если она уже занята другой программой, зарегистрировать её не получится.'
                                      : 'Горячая клавиша отключена.',
                                );
                              },
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Блокировать при сворачивании или уходе в фон',
                              ),
                              subtitle: Text(
                                'Windows: при скрытии окна в трей / Android: при уходе приложения в фон',
                                style: theme.textTheme.labelSmall,
                              ),
                              value: s.lockOnHide,
                              onChanged: (v) => controller.updateSettings(
                                (x) => x.lockOnHide = v,
                              ),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Папка входящих сканов (наблюдение)',
                              ),
                              subtitle: Text(
                                'Новые PDF и изображения из выбранной папки автоматически попадают во «Входящие»',
                                style: theme.textTheme.labelSmall,
                              ),
                              value:
                                  s.watchFolderEnabled &&
                                  s.watchFolderPath.isNotEmpty,
                              onChanged: s.watchFolderPath.isEmpty
                                  ? null
                                  : (v) => controller.updateSettings(
                                      (x) => x.watchFolderEnabled = v,
                                    ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _watchFolder,
                                      enabled: !_working,
                                      decoration: const InputDecoration(
                                        labelText: 'Папка отслеживания',
                                        prefixIcon: Icon(
                                          Icons.folder_outlined,
                                          size: 18,
                                        ),
                                        isDense: true,
                                      ),
                                      onSubmitted: (_) => _saveWatchFolder(),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Выбрать папку',
                                    onPressed: _working
                                        ? null
                                        : _pickWatchFolder,
                                    icon: const Icon(
                                      Icons.drive_folder_upload_outlined,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Сохранить папку',
                                    onPressed: _working
                                        ? null
                                        : _saveWatchFolder,
                                    icon: const Icon(Icons.check_rounded),
                                  ),
                                ],
                              ),
                            ),
                            if (s.watchFolderPath.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'После импорта файл:',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                    DropdownButton<String>(
                                      value:
                                          const {
                                            'move',
                                            'delete',
                                            'keep',
                                          }.contains(s.watchFolderAction)
                                          ? s.watchFolderAction
                                          : 'move',
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'move',
                                          child: Text(
                                            'Перенести в «Импортированные»',
                                          ),
                                        ),
                                        DropdownMenuItem(
                                          value: 'delete',
                                          child: Text('Удалить из папки'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'keep',
                                          child: Text('Оставить на месте'),
                                        ),
                                      ],
                                      onChanged: (v) =>
                                          controller.updateSettings(
                                            (x) => x.watchFolderAction =
                                                v ?? 'move',
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // ---------------- Auto-update ----------------
                    SectionCard(
                      title: 'Автообновление и релизы GitHub',
                      subtitle:
                          'Текущая версия: $appVersionName (сборка $appVersionCode). Источники: локальная/сетевая папка, резервное зеркало (URL или папка) и публичные GitHub Releases репозитория ${controller.releaseService.repo}. Пакет устанавливается только после проверки размера и SHA-256; токены не используются',
                      icon: Icons.system_update_rounded,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: s.autoUpdateEnabled,
                            onChanged: _working
                                ? null
                                : (v) async {
                                    await controller.updateSettings(
                                      (x) => x.autoUpdateEnabled = v,
                                    );
                                    if (v) unawaited(_checkUpdates());
                                  },
                            title: const Text(
                              'Автоматически искать обновления',
                            ),
                            subtitle: Text(
                              'При разблокировке и каждые 6 часов, пока приложение открыто (кнопка «Проверить обновления» ищет по всем источникам сразу)',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: s.autoUpdateOnlineEnabled,
                            onChanged: _working
                                ? null
                                : (v) => controller.updateSettings(
                                    (x) => x.autoUpdateOnlineEnabled = v,
                                  ),
                            title: const Text(
                              'Проверять GitHub и зеркало (URL) в фоне',
                            ),
                            subtitle: Text(
                              'Фоновая проверка обращается к публичному GitHub API и зеркалу по URL; локальная/сетевая папка и папка-зеркало проверяются всегда. Выключите для полностью офлайн-фонового режима (ручная кнопка всё равно проверяет все источники)',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _updateFolder,
                                  enabled: !_working,
                                  decoration: InputDecoration(
                                    labelText: 'Папка обновлений',
                                    hintText: controller.updateFolder.path,
                                    prefixIcon: const Icon(
                                      Icons.folder_outlined,
                                      size: 18,
                                    ),
                                    isDense: true,
                                  ),
                                  onSubmitted: (_) => _saveUpdateFolder(),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Выбрать папку',
                                onPressed: _working ? null : _pickUpdateFolder,
                                icon: const Icon(
                                  Icons.drive_folder_upload_outlined,
                                ),
                              ),
                              if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS)
                                IconButton(
                                  tooltip: 'Открыть папку обновлений',
                                  onPressed: _working
                                      ? null
                                      : () async {
                                          await _saveUpdateFolder();
                                          await controller.openUpdateFolder();
                                        },
                                  icon: const Icon(Icons.folder_open_rounded),
                                ),
                              IconButton(
                                tooltip: 'Сохранить папку',
                                onPressed: _working ? null : _saveUpdateFolder,
                                icon: const Icon(Icons.check_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'По умолчанию: ${controller.updateFolder.path}. Можно положить docradar_update.json + пакет либо просто скопировать .zip (Windows) / .apk (Android) без манифеста — всё проверяется и устанавливается офлайн с сохранением данных.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _updateMirror,
                                  enabled: !_working,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Резервное зеркало (URL или папка)',
                                    hintText: 'https://mirror.example.com/docradar/ или D:\\Mirror\\DocRadar',
                                    prefixIcon: Icon(
                                      Icons.cloud_outlined,
                                      size: 18,
                                    ),
                                    isDense: true,
                                  ),
                                  onSubmitted: (_) => _saveUpdateMirror(),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Сохранить зеркало',
                                onPressed: _working ? null : _saveUpdateMirror,
                                icon: const Icon(Icons.check_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Зеркало: HTTPS-адрес каталога с docradar_update.json (или прямой JSON-манифест) либо локальная/сетевая папка. Используется, если GitHub недоступен или ограничен по запросам; HTTP разрешён только для localhost.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: s.autoUpdateAutoInstall,
                            onChanged: _working
                                ? null
                                : (v) => controller.updateSettings(
                                    (x) => x.autoUpdateAutoInstall = v,
                                  ),
                            title: const Text(
                              'Устанавливать автоматически после проверки SHA-256',
                            ),
                            subtitle: Text(
                              'Только для доверенной локальной папки: манифест не подписан, проверяется целостность (SHA-256), но не авторство',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _working || controller.updateChecking
                                    ? null
                                    : _checkUpdates,
                                icon: controller.updateChecking
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.refresh_rounded,
                                        size: 17,
                                      ),
                                label: const Text('Проверить обновления'),
                              ),
                              if (controller.availableUpdate != null)
                                FilledButton.icon(
                                  onPressed: _working ? null : _installUpdate,
                                  icon: const Icon(
                                    Icons.system_update_alt_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    'Установить ${controller.availableUpdate!.version}',
                                  ),
                                ),
                              OutlinedButton.icon(
                                key: const Key('settings-install-update-file'),
                                onPressed: _working || controller.updateChecking
                                    ? null
                                    : _installUpdateFromFile,
                                icon: const Icon(
                                  Icons.upload_file_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  !kIsWeb && Platform.isAndroid
                                      ? 'Из файла (.apk)'
                                      : 'Из файла (.zip)',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => context.go('/releases'),
                                icon: const Icon(
                                  Icons.new_releases_outlined,
                                  size: 17,
                                ),
                                label: const Text('Релизы GitHub'),
                              ),
                            ],
                          ),
                          if (controller.updateChecking ||
                              controller.updateProgress != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              controller.updateProgress?.message ??
                                  'Проверка обновлений…',
                              style: theme.textTheme.labelSmall,
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: controller.updateProgress?.fraction,
                            ),
                          ],
                          if (controller.availableUpdate != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer
                                    .withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Доступно обновление ${controller.availableUpdate!.version} (сборка ${controller.availableUpdate!.buildNumber})',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (controller.availableUpdate!.releasedAt !=
                                      null)
                                    Text(
                                      'Опубликовано: ${formatDateTime(controller.availableUpdate!.releasedAt!.toLocal())}',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  if (controller.availableUpdate!.notes
                                      .trim()
                                      .isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      controller.availableUpdate!.notes.trim(),
                                      style: theme.textTheme.bodySmall,
                                      maxLines: 6,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Text(
                                    'Пакет: ${controller.availableUpdate!.spec.fileName} · SHA-256 ${controller.availableUpdate!.spec.sha256.substring(0, 16)}…',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (controller.updateCheck != null) ...[
                            const SizedBox(height: 6),
                            if (controller.updateCheck!.status !=
                                UpdateCheckStatus.updateAvailable)
                              Text(
                                controller.updateCheck!.message,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color:
                                      controller.updateCheck!.status ==
                                              UpdateCheckStatus.hashMismatch ||
                                          controller.updateCheck!.status ==
                                              UpdateCheckStatus
                                                  .invalidManifest ||
                                          controller.updateCheck!.status ==
                                              UpdateCheckStatus.sizeMismatch ||
                                          controller.updateCheck!.status ==
                                              UpdateCheckStatus.error ||
                                          controller.updateCheck!.status ==
                                              UpdateCheckStatus.missingFile
                                      ? theme.colorScheme.error
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            for (final attempt
                                in controller.updateCheck!.attempts)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  '${attempt.label}: ${attempt.message}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: attempt.ok
                                        ? theme.colorScheme.onSurfaceVariant
                                        : theme.colorScheme.error,
                                  ),
                                ),
                              ),
                            if (controller.updateCheck!.usedFallback)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  'Использован резервный источник (fallback).',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                          if (controller.lastUpdateCheckAt != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Последняя проверка: ${formatDateTime(controller.lastUpdateCheckAt!)}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ---------------- Tools & OCR ----------------
                    SectionCard(
                      title: 'Инструменты и распознавание',
                      subtitle: 'Сканер, калькулятор сроков, шаблоны, дубликаты, справка и очередь OCR',
                      icon: Icons.build_circle_outlined,
                      child: Column(
                        children: [
                          _SettingRow(
                            icon: Icons.document_scanner_outlined,
                            title: 'Сканер документов',
                            subtitle: 'Многостраничный захват с камеры/галереи, фильтр «Ч/Б документ» и сборка в один PDF',
                            action: OutlinedButton.icon(
                              onPressed: () => context.go('/scan'),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('Открыть'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.playlist_play_rounded,
                            title: 'Очередь распознавания (OCR)',
                            subtitle: controller.pendingOcrAttachments.isEmpty
                                ? 'Ожидающих и неудавшихся распознаваний нет'
                                : 'Ожидают распознавания вложений: ${controller.pendingOcrAttachments.length}',
                            action: OutlinedButton.icon(
                              onPressed:
                                  _working ||
                                      controller.busy ||
                                      controller.pendingOcrAttachments.isEmpty
                                  ? null
                                  : _runPendingOcr,
                              icon: const Icon(
                                Icons.document_scanner_outlined,
                                size: 17,
                              ),
                              label: const Text('Распознать все'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.calculate_outlined,
                            title: 'Калькулятор сроков',
                            subtitle: 'Календарные и рабочие дни по производственному календарю РФ, окно подачи и предупреждение о выходных',
                            action: OutlinedButton.icon(
                              onPressed: () => context.go('/calculator'),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('Открыть'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.bookmarks_outlined,
                            title: 'Шаблоны карточек',
                            subtitle: 'Встроенные 12 шаблонов и собственные: тип, категория, окно подачи, буферы и стоимость',
                            action: OutlinedButton.icon(
                              onPressed: () => context.go('/templates'),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('Открыть'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.file_copy_outlined,
                            title: 'Дубликаты',
                            subtitle: 'Точные копии файлов по SHA-256 и логические дубликаты карточек по номеру и дате',
                            action: OutlinedButton.icon(
                              onPressed: () => context.go('/duplicates'),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('Открыть'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.help_outline_rounded,
                            title: 'Справка и возможности',
                            subtitle: 'Горячие клавиши, статус движка OCR (Windows.Media.Ocr / Tesseract) и офлайн-безопасность',
                            action: OutlinedButton.icon(
                              onPressed: () => context.go('/help'),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('Открыть'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.calendar_month_outlined,
                            title: 'Производственный календарь РФ',
                            subtitle: 'Локальный импорт обновлений на будущие годы (JSON) — файл calendar_update.json загружается автоматически при запуске',
                            action: OutlinedButton.icon(
                              onPressed: _working ? null : _importCalendar,
                              icon: const Icon(
                                Icons.upload_file_rounded,
                                size: 17,
                              ),
                              label: const Text('Импортировать JSON'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ---------------- OCR & scanner preferences ----------------
                    SectionCard(
                      title: 'Распознавание текста (OCR) и сканер',
                      subtitle: 'Языки, сегментация и предобработка применяются к новым запускам OCR и сканированию; всё работает офлайн',
                      icon: Icons.document_scanner_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Язык распознавания',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final lang in OcrOptions.supportedLanguages)
                                ChoiceChip(
                                  key: ValueKey('ocr-lang-$lang'),
                                  label: Text(
                                    OcrOptions.languageLabels[lang] ?? lang,
                                  ),
                                  selected: s.ocrLanguage == lang,
                                  onSelected: (_) => controller.updateSettings(
                                    (s) => s.ocrLanguage = lang,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Сегментация страницы (Tesseract PSM)',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final psm in OcrOptions.supportedPsm)
                                ChoiceChip(
                                  key: ValueKey('ocr-psm-$psm'),
                                  label: Text(
                                    OcrOptions.psmLabels[psm] ?? '$psm',
                                  ),
                                  selected: s.ocrPsm == psm,
                                  onSelected: (_) => controller.updateSettings(
                                    (s) => s.ocrPsm = psm,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Предобработка изображений перед OCR',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final mode in OcrPreprocessMode.values)
                                ChoiceChip(
                                  key: ValueKey('ocr-preprocess-${mode.name}'),
                                  label: Text(mode.labelRu),
                                  selected: s.ocrPreprocess == mode.name,
                                  onSelected: (_) => controller.updateSettings(
                                    (s) => s.ocrPreprocess = mode.name,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            OcrPreprocessModeX.parse(s.ocrPreprocess)
                                .descriptionRu,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SwitchListTile(
                            key: const ValueKey('ocr-autocrop'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.ocrAutoCrop,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.ocrAutoCrop = v,
                            ),
                            title: const Text('Автообрезка белых полей'),
                            subtitle: const Text(
                              'Убирает поля скана перед распознаванием',
                            ),
                          ),
                          SwitchListTile(
                            key: const ValueKey('ocr-deskew'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.ocrDeskew,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.ocrDeskew = v,
                            ),
                            title: const Text('Выравнивание перекоса'),
                            subtitle: const Text(
                              'Компенсирует наклон страницы до ±8°',
                            ),
                          ),
                          SwitchListTile(
                            key: const ValueKey('ocr-retry'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.ocrRetryLowQuality,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.ocrRetryLowQuality = v,
                            ),
                            title: const Text('Повтор при плохом результате'),
                            subtitle: const Text(
                              'Второй проход с альтернативной обработкой или PSM',
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.ocrAutoRotate90,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.ocrAutoRotate90 = v,
                            ),
                            title: const Text(
                              'Автоповорот перевёрнутых сканов (90°/180°/270°)',
                            ),
                            subtitle: const Text(
                              'Запускается автоматически при пустом или слабом первом проходе OCR',
                            ),
                          ),
                          SwitchListTile(
                            key: const ValueKey('archive-auto-route'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.archiveAutoRouteEnabled,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.archiveAutoRouteEnabled = v,
                            ),
                            title: const Text('Автосортировка после OCR'),
                            subtitle: const Text(
                              'Раскладывать документы по правилам, ключевым словам и локальному обучению',
                            ),
                          ),
                          SwitchListTile(
                            key: const ValueKey('archive-auto-archive'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.autoArchiveAfterDays > 0,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.autoArchiveAfterDays = v ? 14 : 0,
                            ),
                            title: const Text(
                              'Автоархивация закрытых документов',
                            ),
                            subtitle: Text(
                              s.autoArchiveAfterDays > 0
                                  ? 'Через ${s.autoArchiveAfterDays} дн. после статуса «Исполнено»'
                                  : 'Выключено',
                            ),
                          ),
                          if (s.autoArchiveAfterDays > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final d in const [7, 14, 30, 60])
                                    ChoiceChip(
                                      key: ValueKey('auto-archive-days-$d'),
                                      label: Text('$d дн.'),
                                      selected: s.autoArchiveAfterDays == d,
                                      onSelected: (_) =>
                                          controller.updateSettings(
                                            (x) => x.autoArchiveAfterDays = d,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 4),
                          Text(
                            'Порог автопереноса (без подтверждения)',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final v in const [
                                0.70,
                                0.75,
                                0.80,
                                0.85,
                                0.90,
                              ])
                                ChoiceChip(
                                  key: ValueKey('routing-high-$v'),
                                  label: Text('${(v * 100).round()}%'),
                                  selected:
                                      (s.routingHighThreshold - v).abs() <
                                      0.001,
                                  onSelected: (_) => controller.updateSettings((
                                    x,
                                  ) {
                                    x.routingHighThreshold = v;
                                    if (x.routingMediumThreshold > v - 0.05) {
                                      x.routingMediumThreshold = (v - 0.05)
                                          .clamp(0.20, 0.79);
                                    }
                                  }),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Порог предложения в один клик',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final v in const [0.40, 0.50, 0.60, 0.70])
                                ChoiceChip(
                                  key: ValueKey('routing-medium-$v'),
                                  label: Text('${(v * 100).round()}%'),
                                  selected:
                                      (s.routingMediumThreshold - v).abs() <
                                      0.001,
                                  onSelected: v < s.routingHighThreshold
                                      ? (_) => controller.updateSettings(
                                          (x) => x.routingMediumThreshold = v,
                                        )
                                      : null,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Лимит кэша оригиналов на Android (On-Demand)',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final mb in const [
                                100,
                                500,
                                1024,
                                5120,
                                10240,
                              ])
                                ChoiceChip(
                                  key: ValueKey('archive-cache-$mb'),
                                  label: Text(
                                    mb >= 1024 ? '${mb ~/ 1024} ГБ' : '$mb МБ',
                                  ),
                                  selected: s.archiveCacheLimitMb == mb,
                                  onSelected: (_) => controller.updateSettings(
                                    (x) => x.archiveCacheLimitMb = mb,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Автовыгрузка сканов с телефона после ack ПК',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final d in const [0, 3, 7, 14, 30])
                                ChoiceChip(
                                  key: ValueKey('archive-offload-$d'),
                                  label: Text(d == 0 ? 'Выкл' : '$d дн.'),
                                  selected: s.archiveOffloadAfterDays == d,
                                  onSelected: (_) => controller.updateSettings(
                                    (x) => x.archiveOffloadAfterDays = d,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SwitchListTile(
                            key: const ValueKey('archive-auto-pin-hot'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.archiveAutoPinHot,
                            onChanged: (v) => controller.updateSettings(
                              (x) => x.archiveAutoPinHot = v,
                            ),
                            title: const Text(
                              'Автозакреплять срочные документы на Android',
                            ),
                            subtitle: const Text(
                              'Красные/оранжевые/жёлтые статусы и открытые предписания всегда остаются офлайн',
                            ),
                          ),
                          const SizedBox(height: 10),
                          SwitchListTile(
                            key: const ValueKey('ocr-auto-import'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.ocrAutoOnImport,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.ocrAutoOnImport = v,
                            ),
                            title: const Text('Распознавать сразу при импорте'),
                            subtitle: const Text(
                              'Если выключено, файлы ждут в очереди OCR',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Лимит страниц PDF для OCR',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final n in const [20, 40, 80, 120])
                                ChoiceChip(
                                  key: ValueKey('ocr-max-pages-$n'),
                                  label: Text('$n'),
                                  selected: s.ocrMaxPages == n,
                                  onSelected: (_) => controller.updateSettings(
                                    (s) => s.ocrMaxPages = n,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'DPI растрирования PDF',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final dpi in const [200, 250, 300])
                                ChoiceChip(
                                  key: ValueKey('ocr-dpi-$dpi'),
                                  label: Text('$dpi'),
                                  selected: s.ocrRasterDpi.round() == dpi,
                                  onSelected: (_) => controller.updateSettings(
                                    (s) => s.ocrRasterDpi = dpi.toDouble(),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Сканер по умолчанию',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final entry in const {
                                'bw': 'Ч/Б документ',
                                'gray': 'Серый',
                                'color': 'Цветной',
                                'original': 'Оригинал',
                              }.entries)
                                ChoiceChip(
                                  key: ValueKey('scan-default-${entry.key}'),
                                  label: Text(entry.value),
                                  selected: s.scanDefaultFilter == entry.key,
                                  onSelected: (_) => controller.updateSettings(
                                    (s) => s.scanDefaultFilter = entry.key,
                                  ),
                                ),
                            ],
                          ),
                          SwitchListTile(
                            key: const ValueKey('scan-default-autocrop'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.scanAutoCrop,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.scanAutoCrop = v,
                            ),
                            title: const Text('Автообрезка полей в сканере'),
                          ),
                          SwitchListTile(
                            key: const ValueKey('scan-default-deskew'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: s.scanAutoStraighten,
                            onChanged: (v) => controller.updateSettings(
                              (s) => s.scanAutoStraighten = v,
                            ),
                            title: const Text(
                              'Выравнивание перекоса в сканере',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _probeOcrEngine,
                                icon: const Icon(
                                  Icons.fact_check_outlined,
                                  size: 17,
                                ),
                                label: const Text('Проверить движок OCR'),
                              ),
                              OutlinedButton.icon(
                                onPressed:
                                    _working ||
                                        controller.busy ||
                                        controller.pendingOcrAttachments.isEmpty
                                    ? null
                                    : _runPendingOcr,
                                icon: const Icon(
                                  Icons.playlist_play_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  'Очередь OCR (${controller.pendingOcrAttachments.length})',
                                ),
                              ),
                              if (controller.pendingOcrAttachments.any(
                                (a) => a.ocrStatus == 'failed',
                              ))
                                OutlinedButton.icon(
                                  onPressed: _working || controller.busy
                                      ? null
                                      : () => _runPendingOcr(onlyFailed: true),
                                  icon: const Icon(
                                    Icons.replay_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('Только ошибки'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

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
                            action: OutlinedButton.icon(
                              onPressed: _working ? null : _changePassword,
                              icon: const Icon(Icons.key_rounded, size: 17),
                              label: const Text('Изменить пароль'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.restore_page_outlined,
                            title: 'Код восстановления (24 слова BIP-39)',
                            subtitle: 'Позволяет задать новый мастер-пароль, если вы его забыли. Храните код отдельно от устройства.',
                            action: OutlinedButton.icon(
                              onPressed: _working
                                  ? null
                                  : _regenerateRecoveryKey,
                              icon: const Icon(
                                Icons.autorenew_rounded,
                                size: 17,
                              ),
                              label: const Text('Новый код'),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.delete_sweep_outlined,
                            title: 'Корзина: автоочистка',
                            subtitle: 'Через сколько дней безвозвратно удалять документы из корзины (включая зашифрованные файлы)',
                            action: DropdownButton<int>(
                              value:
                                  TrashPolicy.retentionChoices.contains(
                                    s.trashRetentionDays,
                                  )
                                  ? s.trashRetentionDays
                                  : 90,
                              items: [
                                for (final d in TrashPolicy.retentionChoices)
                                  DropdownMenuItem(
                                    value: d,
                                    child: Text(TrashPolicy.labelFor(d)),
                                  ),
                              ],
                              onChanged: (v) => controller.updateSettings(
                                (x) => x.trashRetentionDays = v ?? 90,
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.mobile_friendly_outlined,
                            title: 'Блокировка при сворачивании',
                            subtitle: 'Таймаут автоблокировки при сворачивании приложения (AppLifecycleState.paused)',
                            action: DropdownButton<int>(
                              value:
                                  const {
                                    0,
                                    1,
                                    5,
                                    15,
                                  }.contains(s.pauseAutoLockMinutes)
                                  ? s.pauseAutoLockMinutes
                                  : 1,
                              items: const [
                                DropdownMenuItem(
                                  value: 0,
                                  child: Text('Сразу'),
                                ),
                                DropdownMenuItem(
                                  value: 1,
                                  child: Text('1 минута'),
                                ),
                                DropdownMenuItem(
                                  value: 5,
                                  child: Text('5 минут'),
                                ),
                                DropdownMenuItem(
                                  value: 15,
                                  child: Text('15 минут'),
                                ),
                              ],
                              onChanged: (v) => controller.updateSettings(
                                (x) => x.pauseAutoLockMinutes = v ?? 1,
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Автоблокировка по бездействию',
                                      ),
                                      Text(
                                        'Через сколько минут без действий закрыть хранилище, если окно открыто',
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
                                const SizedBox(width: 12),
                                DropdownButton<int>(
                                  value:
                                      const {
                                        0,
                                        1,
                                        5,
                                        15,
                                      }.contains(s.autoLockMinutes)
                                      ? s.autoLockMinutes
                                      : 5,
                                  items: const [
                                    DropdownMenuItem(
                                      value: 1,
                                      child: Text('1 минута'),
                                    ),
                                    DropdownMenuItem(
                                      value: 5,
                                      child: Text('5 минут'),
                                    ),
                                    DropdownMenuItem(
                                      value: 15,
                                      child: Text('15 минут'),
                                    ),
                                    DropdownMenuItem(
                                      value: 0,
                                      child: Text('Никогда'),
                                    ),
                                  ],
                                  onChanged: (v) => controller.updateSettings(
                                    (x) => x.autoLockMinutes = v ?? 5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!kIsWeb && Platform.isAndroid) ...[
                            const Divider(height: 1),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              secondary: const Icon(
                                Icons.visibility_off_outlined,
                                size: 22,
                              ),
                              title: const Text(
                                'Защита от скриншотов (FLAG_SECURE)',
                              ),
                              subtitle: Text(
                                'Запрещает снимки экрана и скрывает содержимое в списке недавних приложений',
                                style: theme.textTheme.labelSmall,
                              ),
                              value: s.secureScreen,
                              onChanged: (v) => controller.updateSettings(
                                (x) => x.secureScreen = v,
                              ),
                            ),
                          ],
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            secondary: const Icon(
                              Icons.fingerprint_rounded,
                              size: 22,
                            ),
                            title: const Text('Вход по биометрии'),
                            subtitle: Text(
                              controller.biometricsAvailable
                                  ? 'Отпечаток / лицо разблокируют ключ из системного хранилища. После смены пароля биометрия перепривязывается.'
                                  : 'Биометрия недоступна на этом устройстве или не настроена в системе',
                              style: theme.textTheme.labelSmall,
                            ),
                            value: controller.biometricsEnabled,
                            onChanged:
                                controller.biometricsAvailable && !_working
                                ? _toggleBiometrics
                                : null,
                          ),
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.auto_fix_high_rounded,
                            title: 'Готовый комплект данных',
                            subtitle: 'Безопасно дополнит хранилище всеми 5 пресетами папок и правил, 5 умными папками, тегами, досье и примерами документов (существующие данные не удаляются).',
                            action: OutlinedButton.icon(
                              onPressed: controller.busy
                                  ? null
                                  : () async {
                                      final res = await controller
                                          .populateStarterWorkspace();
                                      if (res != null && context.mounted) {
                                        showSnack(context, res.summary);
                                      }
                                    },
                              icon: const Icon(
                                Icons.auto_fix_high_rounded,
                                size: 17,
                              ),
                              label: const Text('Заполнить'),
                            ),
                          ),
                          if (controller.hasQuickStartKey) ...[
                            const Divider(height: 1),
                            _SettingRow(
                              icon: Icons.no_encryption_gmailerrorred_outlined,
                              title: 'Быстрый вход без ввода пароля',
                              subtitle: 'Сейчас включён автоматический ключ быстрого старта. Отключите его, чтобы требовать мастер-пароль при входе.',
                              action: OutlinedButton.icon(
                                onPressed: () async {
                                  await controller.disableQuickStartPassword();
                                  if (context.mounted) {
                                    showSnack(
                                      context,
                                      'Быстрый вход отключён.',
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.lock_outline_rounded,
                                  size: 17,
                                ),
                                label: const Text('Отключить'),
                              ),
                            ),
                          ],
                          const Divider(height: 1),
                          _SettingRow(
                            icon: Icons.emergency_rounded,
                            title: 'Экстренная блокировка (Panic Lock)',
                            subtitle:
                                'Немедленно закрывает базу, затирает ключи и временные файлы, скрывает окно${isDesktop ? ' (${_hotkeyLabel()})' : ''}.',
                            action: OutlinedButton.icon(
                              onPressed: _panicLock,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: DocRadarColors.trafficOverdue,
                                side: BorderSide(
                                  color: DocRadarColors.trafficOverdue
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                              icon: const Icon(Icons.lock_rounded, size: 17),
                              label: const Text('Заблокировать'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ---------------- Web access ----------------
                    SectionCard(
                      title: 'Веб-доступ (HTTPS, Zero-Knowledge)',
                      subtitle: 'Встроенный сервер отдаёт Flutter Web-клиент и зашифрованный API; TunnelManager публикует HTTPS-ссылку и следит за туннелем. Мастер-пароль не покидает браузер.',
                      icon: Icons.language_rounded,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                controller.webAccessServerRunning
                                    ? Icons.circle
                                    : Icons.circle_outlined,
                                size: 12,
                                color: controller.webAccessServerRunning
                                    ? DocRadarColors.trafficOk
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  controller.webAccessServerRunning
                                      ? 'Веб-доступ активен: ${controller.webAccessPublicUrl ?? controller.webAccessLocalUrl ?? ''}'
                                      : 'Веб-доступ выключен',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () => context.go('/web-access'),
                            icon: const Icon(
                              Icons.settings_ethernet_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Настроить веб-доступ, PIN и сессии',
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            key: const Key('settings-open-power-btn'),
                            onPressed: () => context.go('/power'),
                            icon: const Icon(
                              Icons.power_settings_new_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Питание ПК, Telegram E2EE-мост и OmniCore',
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
                        onPressed: _working || controller.busy
                            ? null
                            : () => _createBackup(),
                        icon: const Icon(Icons.save_rounded, size: 17),
                        label: const Text('Создать копию'),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                size: 15,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  s.lastBackupAt == null
                                      ? 'Резервные копии ещё не создавались.'
                                      : 'Последняя копия: ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(s.lastBackupAt!))}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Автоматические резервные копии'),
                            subtitle: Text(
                              'Локальная зашифрованная копия при запуске, если прошло достаточно дней. Старые копии сверх лимита удаляются.',
                              style: theme.textTheme.labelSmall,
                            ),
                            value: s.backupAutoEnabled,
                            onChanged: (v) => controller.updateSettings(
                              (x) => x.backupAutoEnabled = v,
                            ),
                          ),
                          if (s.backupAutoEnabled)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Wrap(
                                spacing: 16,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Каждые',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      const SizedBox(width: 6),
                                      DropdownButton<int>(
                                        value:
                                            const {
                                              1,
                                              3,
                                              7,
                                              14,
                                              30,
                                            }.contains(s.backupIntervalDays)
                                            ? s.backupIntervalDays
                                            : 1,
                                        items: const [
                                          DropdownMenuItem(
                                            value: 1,
                                            child: Text('1 день'),
                                          ),
                                          DropdownMenuItem(
                                            value: 3,
                                            child: Text('3 дня'),
                                          ),
                                          DropdownMenuItem(
                                            value: 7,
                                            child: Text('7 дней'),
                                          ),
                                          DropdownMenuItem(
                                            value: 14,
                                            child: Text('14 дней'),
                                          ),
                                          DropdownMenuItem(
                                            value: 30,
                                            child: Text('30 дней'),
                                          ),
                                        ],
                                        onChanged: (v) =>
                                            controller.updateSettings(
                                              (x) =>
                                                  x.backupIntervalDays = v ?? 1,
                                            ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Хранить',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      const SizedBox(width: 6),
                                      DropdownButton<int>(
                                        value:
                                            const {
                                              3,
                                              5,
                                              10,
                                              20,
                                            }.contains(s.backupRetention)
                                            ? s.backupRetention
                                            : 10,
                                        items: const [
                                          DropdownMenuItem(
                                            value: 3,
                                            child: Text('3 копии'),
                                          ),
                                          DropdownMenuItem(
                                            value: 5,
                                            child: Text('5 копий'),
                                          ),
                                          DropdownMenuItem(
                                            value: 10,
                                            child: Text('10 копий'),
                                          ),
                                          DropdownMenuItem(
                                            value: 20,
                                            child: Text('20 копий'),
                                          ),
                                        ],
                                        onChanged: (v) =>
                                            controller.updateSettings(
                                              (x) =>
                                                  x.backupRetention = v ?? 10,
                                            ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 10),
                          if (_backups.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.inventory_outlined,
                                    size: 20,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'В папке хранилища пока нет резервных копий. Создайте первую кнопкой «Создать копию» — она появится в списке ниже и сохранится вне базы данных.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                            height: 1.4,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                              child: Column(
                                children: [
                                  for (var i = 0; i < _backups.length; i++) ...[
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        children: [
                                          SoftIcon(
                                            icon: Icons.archive_outlined,
                                            color: DocRadarColors.petrol,
                                            size: 34,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _backups[i].name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                                Text(
                                                  '${formatBytes(_backups[i].sizeBytes)}${_backups[i].modifiedAt != null ? ' · ${formatDateTime(_backups[i].modifiedAt!)}' : ''}',
                                                  style: theme
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: theme
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip:
                                                'Восстановить из этой копии',
                                            onPressed:
                                                _working || controller.busy
                                                ? null
                                                : () => _restoreLocal(
                                                    _backups[i],
                                                  ),
                                            icon: const Icon(
                                              Icons
                                                  .settings_backup_restore_rounded,
                                              size: 20,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Удалить копию',
                                            onPressed:
                                                _working || controller.busy
                                                ? null
                                                : () => _deleteBackup(
                                                    _backups[i],
                                                  ),
                                            icon: Icon(
                                              Icons.delete_outline_rounded,
                                              size: 20,
                                              color: theme.colorScheme.error,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (i < _backups.length - 1)
                                      const Divider(height: 1),
                                  ],
                                ],
                              ),
                            ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _working || controller.busy
                                    ? null
                                    : _pickAndRestore,
                                icon: const Icon(
                                  Icons.settings_backup_restore_rounded,
                                  size: 17,
                                ),
                                label: const Text(
                                  'Восстановить из файла .drbackup…',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _working || controller.busy
                                    ? null
                                    : _pickIntoVault,
                                icon: const Icon(
                                  Icons.add_to_drive_outlined,
                                  size: 17,
                                ),
                                label: const Text(
                                  'Добавить копию в хранилище…',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed:
                                    _working ||
                                        controller.busy ||
                                        _backups.isEmpty
                                    ? null
                                    : _verifyBackups,
                                icon: const Icon(
                                  Icons.verified_user_outlined,
                                  size: 17,
                                ),
                                label: const Text('Проверить копии (SHA-256)'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _working || controller.busy
                                    ? null
                                    : _createIncrementalBackup,
                                icon: const Icon(Icons.save_outlined, size: 17),
                                label: const Text('Инкрементальная .drbak'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _working || controller.busy
                                    ? null
                                    : _pickAndRestoreIncremental,
                                icon: const Icon(
                                  Icons.restore_page_outlined,
                                  size: 17,
                                ),
                                label: const Text(
                                  'Восстановить цепочку .drbak…',
                                ),
                              ),
                            ],
                          ),
                          if (_backupVerify.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            for (final r in _backupVerify)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      r.ok
                                          ? Icons.check_circle_rounded
                                          : Icons.error_rounded,
                                      size: 16,
                                      color: r.ok
                                          ? DocRadarColors.trafficOk
                                          : DocRadarColors.trafficOverdue,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        r.ok
                                            ? '${r.name}: целостность подтверждена (файлов: ${r.filesVerified}, ${formatBytes(r.sizeBytes)})'
                                            : '${r.name}: ${r.error ?? 'ошибка проверки'}',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: r.ok
                                                  ? theme
                                                        .colorScheme
                                                        .onSurfaceVariant
                                                  : theme.colorScheme.error,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          const SizedBox(height: 10),
                          Text(
                            'Восстановление заменяет текущие данные содержимым копии. Перед заменой текущее хранилище автоматически перемещается в папку «vault.pre-restore-…» рядом — данные не удаляются молча. Перенесите .drbackup на другое устройство (Android) через кабель или локальную сеть и восстановите тем же паролем.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.45,
                            ),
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
                            decoration: const InputDecoration(
                              labelText: 'Адрес WebDAV',
                              hintText: 'https://cloud.example.com/remote.php/dav/files/user',
                              prefixIcon: Icon(Icons.link_rounded, size: 18),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _davUser,
                                  decoration: const InputDecoration(
                                    labelText: 'Логин',
                                    prefixIcon: Icon(
                                      Icons.person_outline_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _davPwd,
                                  obscureText: true,
                                  enabled: _davPwdLoaded,
                                  decoration: InputDecoration(
                                    labelText: _davPwdLoaded
                                        ? 'Пароль / токен приложения'
                                        : 'Пароль (загружается…)',
                                    prefixIcon: const Icon(
                                      Icons.lock_outline_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _davFolder,
                                  decoration: const InputDecoration(
                                    labelText: 'Папка на сервере',
                                    prefixIcon: Icon(
                                      Icons.folder_outlined,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 170,
                                child: DropdownButtonFormField<int>(
                                  initialValue:
                                      const {
                                        3,
                                        5,
                                        7,
                                        10,
                                        14,
                                        30,
                                      }.contains(_davRetention)
                                      ? _davRetention
                                      : 7,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Хранить копий',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 3,
                                      child: Text('3 последние'),
                                    ),
                                    DropdownMenuItem(
                                      value: 5,
                                      child: Text('5 последних'),
                                    ),
                                    DropdownMenuItem(
                                      value: 7,
                                      child: Text('7 последних'),
                                    ),
                                    DropdownMenuItem(
                                      value: 10,
                                      child: Text('10 последних'),
                                    ),
                                    DropdownMenuItem(
                                      value: 14,
                                      child: Text('14 последних'),
                                    ),
                                    DropdownMenuItem(
                                      value: 30,
                                      child: Text('30 последних'),
                                    ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _davRetention = v ?? 7),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed:
                                    _working ||
                                        controller.busy ||
                                        !_davPwdLoaded
                                    ? null
                                    : () => _saveWebDav(test: true),
                                icon: const Icon(
                                  Icons.wifi_tethering_rounded,
                                  size: 17,
                                ),
                                label: const Text('Проверить подключение'),
                              ),
                              OutlinedButton.icon(
                                onPressed:
                                    _working ||
                                        controller.busy ||
                                        !_davPwdLoaded
                                    ? null
                                    : () => _saveWebDav(),
                                icon: const Icon(Icons.save_outlined, size: 17),
                                label: const Text('Сохранить параметры'),
                              ),
                              FilledButton.tonalIcon(
                                onPressed:
                                    _working ||
                                        controller.busy ||
                                        !_davPwdLoaded
                                    ? null
                                    : _saveAndUpload,
                                icon: const Icon(
                                  Icons.cloud_upload_rounded,
                                  size: 17,
                                ),
                                label: const Text('Копия + загрузка в WebDAV'),
                              ),
                              OutlinedButton.icon(
                                onPressed:
                                    _working || controller.busy || _remoteBusy
                                    ? null
                                    : _loadRemoteBackups,
                                icon: _remoteBusy
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.cloud_download_outlined,
                                        size: 17,
                                      ),
                                label: const Text('Копии на сервере'),
                              ),
                            ],
                          ),
                          if (_remoteBackups.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Divider(height: 1),
                            for (var i = 0; i < _remoteBackups.length; i++) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.cloud_outlined, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _remoteBackups[i].name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          Text(
                                            '${formatBytes(_remoteBackups[i].sizeBytes)}${_remoteBackups[i].modifiedAt != null ? ' · ${formatDateTime(_remoteBackups[i].modifiedAt!)}' : ''}',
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
                                    IconButton(
                                      tooltip:
                                          'Скачать и восстановить с WebDAV',
                                      onPressed: _working || controller.busy
                                          ? null
                                          : () => _restoreRemote(
                                              _remoteBackups[i],
                                            ),
                                      icon: const Icon(
                                        Icons.settings_backup_restore_rounded,
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (i < _remoteBackups.length - 1)
                                const Divider(height: 1),
                            ],
                          ],
                          const SizedBox(height: 8),
                          Text(
                            'Пароль WebDAV не сохраняется в файлах настроек: он записывается в системное защищённое хранилище ключей. Старые копии сверх лимита удаляются из папки автоматически.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ---------------- Workspaces ----------------
                    SectionCard(
                      title:
                          'Пространства и папки · ${controller.workspaces.length}',
                      subtitle: 'Личные, рабочие и семейные пространства. Приватные скрыты за PIN-кодом или биометрией до разблокировки',
                      icon: Icons.folder_copy_outlined,
                      trailing: OutlinedButton.icon(
                        onPressed: _working ? null : _createWorkspace,
                        icon: const Icon(
                          Icons.create_new_folder_outlined,
                          size: 17,
                        ),
                        label: const Text('Новое'),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (
                            var i = 0;
                            i < controller.workspaces.length;
                            i++
                          ) ...[
                            Builder(
                              builder: (context) {
                                final w = controller.workspaces[i];
                                final isPrivate = w.isPrivate == 1;
                                final locked = controller.isWorkspaceLocked(w);
                                final count = controller.visibleViews
                                    .where((v) => v.workspace.id == w.id)
                                    .length;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color:
                                              (isPrivate
                                                      ? DocRadarColors.petrol
                                                      : theme
                                                            .colorScheme
                                                            .primary)
                                                  .withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Icon(
                                          isPrivate
                                              ? (locked
                                                    ? Icons.lock_rounded
                                                    : Icons.lock_open_rounded)
                                              : Icons.folder_outlined,
                                          size: 18,
                                          color: isPrivate
                                              ? DocRadarColors.petrol
                                              : theme.colorScheme.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    w.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                ),
                                                if (isPrivate) ...[
                                                  const SizedBox(width: 6),
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 1,
                                                        ),
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        color: DocRadarColors
                                                            .petrol
                                                            .withValues(
                                                              alpha: 0.12,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              6,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        'приватное',
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              fontSize: 10,
                                                              color:
                                                                  DocRadarColors
                                                                      .petrol,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            Text(
                                              locked
                                                  ? 'Скрыто · требуется ${controller.hasWorkspacePin(w.id) ? 'PIN-код' : 'биометрия'}'
                                                  : 'Документов: $count${isPrivate ? ' · открыто до блокировки' : ''}',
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
                                      if (isPrivate && locked)
                                        IconButton(
                                          tooltip: 'Открыть пространство',
                                          onPressed: _working
                                              ? null
                                              : () => _unlockWorkspace(w),
                                          icon: const Icon(
                                            Icons.lock_open_rounded,
                                            size: 20,
                                          ),
                                        )
                                      else if (isPrivate)
                                        IconButton(
                                          tooltip: 'Закрыть пространство',
                                          onPressed: () {
                                            controller.lockPrivateWorkspace(
                                              w.id,
                                            );
                                            _say(
                                              'Пространство «${w.name}» закрыто.',
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.lock_outline_rounded,
                                            size: 20,
                                          ),
                                        ),
                                      PopupMenuButton<String>(
                                        tooltip: 'Действия с пространством',
                                        enabled: !_working,
                                        onSelected: (action) {
                                          switch (action) {
                                            case 'rename':
                                              _renameWorkspace(w);
                                            case 'privacy':
                                              _configurePrivateWorkspace(w);
                                            case 'pin':
                                              _changeWorkspacePin(w);
                                            case 'delete':
                                              _deleteWorkspace(w);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(
                                            value: 'rename',
                                            child: Text('Переименовать'),
                                          ),
                                          PopupMenuItem(
                                            value: 'privacy',
                                            child: Text(
                                              isPrivate
                                                  ? 'Снять приватность'
                                                  : 'Сделать приватным…',
                                            ),
                                          ),
                                          if (isPrivate)
                                            const PopupMenuItem(
                                              value: 'pin',
                                              child: Text(
                                                'Задать / сменить PIN-код…',
                                              ),
                                            ),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: const Text(
                                              'Удалить пространство',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            if (i < controller.workspaces.length - 1)
                              const Divider(height: 1),
                          ],
                          if (controller
                              .lockedPrivateWorkspaces
                              .isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () {
                                  controller.lockAllPrivateWorkspaces();
                                  _say('Все приватные пространства закрыты.');
                                },
                                icon: const Icon(Icons.lock_rounded, size: 17),
                                label: const Text(
                                  'Закрыть все приватные пространства',
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            'PIN-код хранится только на этом устройстве в виде хеша и не синхронизируется. Приватность скрывает документы пространства из реестра, поиска, дашборда и отчётов; файлы при этом остаются зашифрованными на диске.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ---------------- Device & vault ----------------
                    SectionCard(
                      title: 'Целостность хранилища',
                      subtitle: 'Офлайн-проверка: каждый зашифрованный файл расшифровывается и сверяется по SHA-256, миниатюры, осиротевшие файлы и корзина',
                      icon: Icons.health_and_safety_outlined,
                      trailing: FilledButton.tonalIcon(
                        onPressed: controller.healthBusy || controller.busy
                            ? null
                            : _runHealthCheck,
                        icon: controller.healthBusy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.fact_check_outlined, size: 17),
                        label: Text(
                          controller.healthBusy
                              ? 'Проверка…'
                              : 'Проверить хранилище',
                        ),
                      ),
                      child: _healthBody(
                        theme,
                        controller,
                        controller.healthReport,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'Устройство и хранилище',
                      icon: Icons.memory_rounded,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _deviceName,
                                  maxLength: 48,
                                  decoration: const InputDecoration(
                                    labelText: 'Имя этого устройства',
                                    helperText: 'Отображается в синхронизации и заголовке.',
                                    prefixIcon: Icon(
                                      Icons.devices_other_rounded,
                                      size: 18,
                                    ),
                                  ),
                                  onSubmitted: (_) => _saveDeviceName(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 18),
                                child: FilledButton.tonalIcon(
                                  onPressed: _working ? null : _saveDeviceName,
                                  icon: const Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('Сохранить'),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 1),
                          const SizedBox(height: 6),
                          InfoRow(
                            label: 'Идентификатор устройства',
                            value: controller.device.id,
                            icon: Icons.tag_rounded,
                          ),
                          InfoRow(
                            label: 'Платформа',
                            value: controller.device.platform,
                            icon: Icons.devices_rounded,
                          ),
                          InfoRow(
                            label: 'Идентификатор хранилища',
                            value: controller.vault.vaultId,
                            icon: Icons.fingerprint_rounded,
                          ),
                          InfoRow(
                            label: 'Версия схемы данных',
                            value:
                                '${controller.vault.meta?.schemaVersion ?? 1}',
                            icon: Icons.account_tree_outlined,
                          ),
                          InfoRow(
                            label: 'Расположение хранилища',
                            value: controller.vaultDir.path,
                            icon: Icons.folder_special_outlined,
                          ),
                          InfoRow(
                            label: 'Документов в реестре',
                            value:
                                '${controller.activeViews.length} (входящих: ${controller.inboxViews.length}, досье: ${controller.dossiers.length})',
                            icon: Icons.inventory_2_outlined,
                          ),
                          InfoRow(
                            label: 'Порт синхронизации',
                            value: '${s.syncPort}',
                            icon: Icons.lan_outlined,
                          ),
                          const Divider(height: 1),
                          const SizedBox(height: 6),
                          InfoRow(
                            label: 'Распознавание текста (OCR)',
                            value: controller.ocrEngineAvailable
                                ? 'Движок доступен: текстовый слой PDF + Tesseract (rus, eng)'
                                : 'Tesseract для изображений недоступен на этом устройстве; текстовый слой PDF распознаётся',
                            icon: Icons.document_scanner_outlined,
                          ),
                          InfoRow(
                            label: 'Режим работы',
                            value: 'Полностью офлайн: без облачных сервисов, телеметрии и внешних API',
                            icon: Icons.lock_outline_rounded,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Text(
                        'DocRadar · OpenCode Edition · v$appVersionName ($appVersionCode) · локальное зашифрованное хранилище документов',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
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

  String _hotkeyLabel() => 'Ctrl+Shift+L';

  Future<void> _runHealthCheck() async {
    final controller = AppScope.read(context);
    final report = await controller.runVaultHealthCheck();
    if (!mounted) return;
    if (report == null) {
      _say(
        controller.errorMessage ?? 'Не удалось выполнить проверку.',
        error: true,
      );
    } else if (report.isHealthy) {
      _say('Проверка завершена: повреждений не обнаружено.');
    }
  }

  Future<void> _cleanOrphans() async {
    final controller = AppScope.read(context);
    final report = controller.healthReport;
    if (report == null) return;
    final ok = await confirmAction(
      context,
      title: 'Удалить осиротевшие файлы?',
      message:
          'Будет удалено файлов: ${report.orphanBlobs.length + report.staleParts.length}. Они не привязаны ни к одной карточке вложения.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final removed = await controller.cleanVaultOrphans();
    if (mounted) _say('Удалено файлов: $removed.');
  }

  Widget _healthBody(
    ThemeData theme,
    AppController controller,
    VaultHealthReport? report,
  ) {
    if (controller.healthBusy) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                controller.healthStage.isNotEmpty
                    ? controller.healthStage
                    : 'Проверка…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
    }
    if (report == null) {
      return Text(
        'Проверка запускается вручную и занимает немного времени. Данные никуда не отправляются.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    final healthy = report.isHealthy;
    final color = healthy
        ? DocRadarColors.trafficOk
        : DocRadarColors.trafficWarning;
    final ratio = report.originalBytes <= 0
        ? '—'
        : '${(report.storageRatio * 100).toStringAsFixed(0)}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(
                healthy
                    ? Icons.verified_user_outlined
                    : Icons.report_problem_outlined,
                size: 18,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  healthy
                      ? 'Хранилище в порядке · проверено ${formatDateTime(report.checkedAt)}'
                      : 'Обнаружены замечания · проверено ${formatDateTime(report.checkedAt)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        InfoRow(
          label: 'База данных',
          value: formatBytes(report.dbSizeBytes),
          icon: Icons.storage_rounded,
        ),
        InfoRow(
          label: 'Вложения',
          value:
              '${report.attachmentsAvailable} из ${report.attachmentsTotal} доступны локально${report.attachmentsMissing > 0 ? ' · ${report.attachmentsMissing} только на синхронизируемых устройствах' : ''}',
          icon: Icons.attachment_rounded,
        ),
        InfoRow(
          label: 'Зашифрованные файлы',
          value:
              '${report.blobFiles} · ${formatBytes(report.encryptedBlobBytes)} (от исходных $ratio)',
          icon: Icons.lock_outline_rounded,
        ),
        InfoRow(
          label: 'Корзина',
          value:
              'документов: ${report.trashDocuments}, пунктов: ${report.trashActionItems}${report.expiredTombstones > 0 ? ' · просрочено к очистке: ${report.expiredTombstones}' : ''}',
          icon: Icons.delete_outline_rounded,
        ),
        InfoRow(
          label: 'Записей в журнале',
          value: '${report.auditRecords}',
          icon: Icons.history_rounded,
        ),
        if (!healthy) ...[
          const SizedBox(height: 6),
          for (final issue in report.issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: DocRadarColors.trafficWarning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(issue, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
          if (report.orphanBlobs.isNotEmpty ||
              report.staleParts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _cleanOrphans,
                icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                label: Text(
                  'Очистить лишние файлы (${report.orphanBlobs.length + report.staleParts.length})',
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _SettingsMessage extends StatelessWidget {
  const _SettingsMessage({
    required this.text,
    required this.isError,
    required this.onClose,
  });
  final String text;
  final bool isError;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError
        ? DocRadarColors.trafficOverdue
        : DocRadarColors.trafficOk;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              isError
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_outline_rounded,
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Скрыть',
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, size: 17),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
  });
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
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  icon,
                  size: 22,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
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
              Text(
                'Пароль шифрует ключ хранилища (KEK через Argon2id). После смены отпечаток ключа и код восстановления пересчитываются; ранее созданные резервные копии по-прежнему требуют прежний пароль.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _current,
                obscureText: !_show,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Текущий пароль *',
                  prefixIcon: Icon(Icons.lock_outline_rounded, size: 18),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _next,
                obscureText: !_show,
                decoration: InputDecoration(
                  labelText: 'Новый пароль *',
                  helperText:
                      'Не менее 8 символов; лучше 12+ или длинная фраза',
                  prefixIcon: const Icon(Icons.password_rounded, size: 18),
                  suffixIcon: IconButton(
                    tooltip: _show ? 'Скрыть пароли' : 'Показать пароли',
                    onPressed: () => setState(() => _show = !_show),
                    icon: Icon(
                      _show
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                    ),
                  ),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _confirm,
                obscureText: !_show,
                decoration: const InputDecoration(
                  labelText: 'Повторите новый пароль *',
                  prefixIcon: Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                  ),
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _submit(),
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.key_rounded, size: 18),
          label: const Text('Изменить пароль'),
        ),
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
      setState(
        () => _error = 'Новый пароль должен содержать не менее 8 символов.',
      );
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
  bool _savedPdf = false;

  Future<void> _savePdf() async {
    try {
      final controller = AppScope.read(context);
      final bytes = await controller.buildRecoverySheetPdf(widget.keyValue);
      final ok = await saveBytesInteractive(
        fileName: 'DocRadar-recovery-sheet.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Сохранить лист экстренного доступа (PDF + QR)',
      );
      if (ok && mounted) setState(() => _savedPdf = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Не удалось сформировать PDF-лист.')),
        );
      }
    }
  }

  Future<void> _save() async {
    final ok = await saveBytesInteractive(
      fileName: 'DocRadar-recovery-key.txt',
      bytes: Uint8List.fromList(
        utf8.encode(
          'DocRadar — код восстановления\n\n${widget.keyValue}\n\nХраните этот файл отдельно от устройства: тот, кто получит код и доступ к файлам хранилища, сможет расшифровать данные.\n',
        ),
      ),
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
      title: Row(
        children: [
          const Icon(Icons.key_rounded, color: DocRadarColors.trafficWarning),
          const SizedBox(width: 8),
          const Expanded(child: Text('Новый код восстановления')),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: SelectableText(
                  widget.keyValue,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: 'DocRadarMono',
                    height: 1.7,
                    letterSpacing: 0.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Код состоит из ${words.length} слов${words.length == 24 ? '' : ''}. Запишите его на бумагу или сохраните в менеджере паролей. Прежний код восстановления больше не действует.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await ClipboardGuard.copy(widget.keyValue);
                      if (mounted) setState(() => _copied = true);
                    },
                    icon: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      size: 17,
                    ),
                    label: Text(_copied ? 'Скопировано' : 'Копировать'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _save,
                    icon: Icon(
                      _saved ? Icons.check_rounded : Icons.download_rounded,
                      size: 17,
                    ),
                    label: Text(_saved ? 'Файл сохранён' : 'Сохранить в файл…'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _savePdf,
                    icon: Icon(
                      _savedPdf
                          ? Icons.check_rounded
                          : Icons.picture_as_pdf_outlined,
                      size: 17,
                    ),
                    label: Text(
                      _savedPdf
                          ? 'PDF-лист сохранён'
                          : 'PDF-лист с QR (для печати)…',
                    ),
                  ),
                ],
              ),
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
            Text(
              'Введите мастер-пароль, действовавший на момент создания копии «${widget.fileName}». Он нужен, чтобы расшифровать контейнер .drbackup.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pwd,
              obscureText: !_show,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Мастер-пароль *',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                suffixIcon: IconButton(
                  tooltip: _show ? 'Скрыть' : 'Показать',
                  onPressed: () => setState(() => _show = !_show),
                  icon: Icon(
                    _show
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    size: 18,
                  ),
                ),
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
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
          onPressed: _submit,
          icon: const Icon(Icons.restore_rounded, size: 18),
          label: const Text('Восстановить'),
        ),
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
