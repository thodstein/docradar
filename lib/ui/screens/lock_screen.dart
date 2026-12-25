import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../services/recovery_key_service.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Locked-vault screen: master password, biometrics, recovery key reset and
/// restoring from a `.drbackup` container.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

enum _LockMode { password, recovery, restore }

class _LockScreenState extends State<LockScreen> {
  final _password = TextEditingController();
  bool _obscure = true;
  _LockMode _mode = _LockMode.password;

  // Recovery reset
  final _recoveryKey = TextEditingController();
  final _newPassword = TextEditingController();
  final _newConfirm = TextEditingController();

  // Restore
  File? _backupFile;
  final List<File> _scratchFiles = [];
  final _backupPassword = TextEditingController();
  String? _localError;
  String? _localInfo;

  @override
  void dispose() {
    _cleanupScratch();
    _password.dispose();
    _recoveryKey.dispose();
    _newPassword.dispose();
    _newConfirm.dispose();
    _backupPassword.dispose();
    super.dispose();
  }

  /// Deletes temporary scratch copies of picked backups. Sync so it is safe to
  /// call from [dispose]; failures are ignored (best-effort cleanup).
  void _cleanupScratch() {
    final files = List<File>.from(_scratchFiles);
    _scratchFiles.clear();
    for (final f in files) {
      try {
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _unlock() async {
    final c = AppScope.read(context);
    if (_password.text.isEmpty) {
      setState(() => _localError = 'Введите мастер-пароль.');
      return;
    }
    setState(() => _localError = null);
    final ok = await c.unlock(_password.text);
    if (ok) _password.clear();
    if (!ok && mounted) setState(() => _localError = c.errorMessage);
  }

  Future<void> _unlockBiometrics() async {
    final c = AppScope.read(context);
    setState(() => _localError = null);
    final ok = await c.unlockWithBiometrics();
    if (!ok && mounted) setState(() => _localError = c.errorMessage);
  }

  Future<void> _unlockQuickStart() async {
    final c = AppScope.read(context);
    setState(() => _localError = null);
    final ok = await c.unlockWithQuickStart();
    if (!ok && mounted) setState(() => _localError = c.errorMessage);
  }

  Future<void> _scanRecoveryQr() async {
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const _RecoveryQrScannerDialog(),
    );
    if (raw == null || !mounted) return;
    final phrase = RecoveryKeyService.phraseFromQr(raw);
    if (phrase == null) {
      setState(
        () =>
            _localError = 'QR-код не содержит 24-словный ключ восстановления.',
      );
      return;
    }
    setState(() {
      _recoveryKey.text = phrase;
      _localError = null;
    });
  }

  Future<void> _resetWithRecovery() async {
    final c = AppScope.read(context);
    setState(() {
      _localError = null;
      _localInfo = null;
    });
    if (_recoveryKey.text.trim().split(RegExp(r'\s+')).length < 12) {
      setState(() => _localError = 'Введите ключ восстановления (24 слова).');
      return;
    }
    if (_newPassword.text.length < 8) {
      setState(
        () => _localError = 'Новый пароль должен быть не короче 8 символов.',
      );
      return;
    }
    if (_newPassword.text != _newConfirm.text) {
      setState(() => _localError = 'Пароли не совпадают.');
      return;
    }
    final ok = await c.resetPasswordWithRecoveryKey(
      _recoveryKey.text,
      _newPassword.text,
    );
    if (!ok) {
      if (mounted)
        setState(
          () => _localError = c.errorMessage ?? 'Не удалось сбросить пароль.',
        );
      return;
    }
    final unlocked = await c.unlock(_newPassword.text);
    if (!unlocked && mounted) {
      setState(
        () => _localError =
            c.errorMessage ?? 'Пароль изменён, но войти не удалось.',
      );
      return;
    }
    _clearSecrets();
  }

  Future<void> _pickBackup() async {
    final res = await pickAndReadFile(
      dialogTitle: 'Выберите резервную копию DocRadar',
      allowedExtensions: const ['drbackup'],
    );
    if (res == null || !mounted) return;
    // Drop any previous scratch copy before writing a new one.
    _cleanupScratch();
    setState(() {
      _backupFile = null;
      _localInfo = null;
    });
    try {
      final tmp = await writeScratchFile(res.$1, res.$2);
      if (!mounted) {
        try {
          if (tmp.existsSync()) tmp.deleteSync();
        } catch (_) {}
        return;
      }
      _scratchFiles.add(tmp);
      setState(() {
        _backupFile = tmp;
        _localError = null;
        _localInfo = 'Выбрана копия: ${res.$1}';
      });
    } catch (e) {
      if (mounted) {
        setState(() => _localError = 'Не удалось прочитать файл: $e');
      }
    }
  }

  Future<void> _restore() async {
    final c = AppScope.read(context);
    final file = _backupFile;
    if (file == null) {
      setState(() => _localError = 'Сначала выберите файл резервной копии.');
      return;
    }
    if (_backupPassword.text.isEmpty) {
      setState(
        () => _localError =
            'Введите мастер-пароль, действовавший на момент создания копии.',
      );
      return;
    }
    setState(() {
      _localError = null;
      _localInfo = null;
    });
    final err = await c.restoreBackup(file, _backupPassword.text);
    if (err != null && mounted) {
      // Keep the scratch copy so the user can retry with the correct password.
      setState(() => _localError = err);
    } else if (err == null) {
      _backupFile = null;
      _cleanupScratch();
      _clearSecrets();
    }
  }

  void _clearSecrets() {
    _password.clear();
    _recoveryKey.clear();
    _newPassword.clear();
    _newConfirm.clear();
    _backupPassword.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final theme = Theme.of(context);
    final error = _localError ?? c.errorMessage;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          theme.colorScheme.primary,
                          const Color(0xFF0A2E33),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.radar_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'DocRadar',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Хранилище заблокировано',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 22),
                  SectionCard(
                    padding: const EdgeInsets.all(22),
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      child: switch (_mode) {
                        _LockMode.password => _buildPassword(theme, c, error),
                        _LockMode.recovery => _buildRecovery(theme, error),
                        _LockMode.restore => _buildRestore(theme, error),
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Ключи и расшифрованные данные не покидают устройство. Все временные файлы удалены.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPassword(ThemeData theme, AppController c, String? error) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _password,
          obscureText: _obscure,
          autofocus: true,
          enabled: !c.busy,
          onSubmitted: (_) => _unlock(),
          decoration: InputDecoration(
            labelText: 'Мастер-пароль',
            prefixIcon: const Icon(Icons.password_rounded, size: 19),
            suffixIcon: IconButton(
              tooltip: _obscure ? 'Показать' : 'Скрыть',
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(
                _obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          _ErrorBox(message: error),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: c.busy ? null : _unlock,
          icon: c.busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.lock_open_rounded, size: 18),
          label: Text(
            c.busy
                ? (c.busyLabel.isEmpty ? 'Расшифровка…' : '${c.busyLabel}…')
                : 'Открыть хранилище',
          ),
        ),
        if (c.hasQuickStartKey) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            key: const Key('lock-quickstart-button'),
            onPressed: c.busy ? null : _unlockQuickStart,
            icon: const Icon(Icons.rocket_launch_rounded, size: 18),
            label: const Text('Быстрый вход (без ввода пароля)'),
          ),
        ],
        if (c.biometricsEnabled) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: c.busy ? null : _unlockBiometrics,
            icon: const Icon(Icons.fingerprint_rounded, size: 19),
            label: const Text('Войти по биометрии'),
          ),
        ],
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: c.busy
                  ? null
                  : () => setState(() {
                      _mode = _LockMode.recovery;
                      _localError = null;
                    }),
              child: const Text('Забыли пароль?'),
            ),
            TextButton.icon(
              onPressed: c.busy
                  ? null
                  : () => setState(() {
                      _mode = _LockMode.restore;
                      _localError = null;
                    }),
              icon: const Icon(Icons.restore_rounded, size: 17),
              label: const Text('Из копии'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRecovery(ThemeData theme, String? error) {
    final c = AppScope.read(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SoftIcon(
              icon: Icons.key_rounded,
              color: DocRadarColors.trafficWarning,
              size: 36,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Сброс пароля по ключу восстановления',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Введите 24 слова ключа через пробел. Документы расшифруются, затем вы зададите новый мастер-пароль.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _recoveryKey,
          maxLines: 3,
          minLines: 2,
          enabled: !c.busy,
          decoration: const InputDecoration(
            labelText: 'Ключ восстановления (24 слова)',
            prefixIcon: Icon(Icons.vpn_key_outlined, size: 19),
          ),
        ),
        if (Platform.isAndroid || Platform.isIOS) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: c.busy ? null : _scanRecoveryQr,
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
            label: const Text('Сканировать QR-код с листа доступа'),
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _newPassword,
          obscureText: true,
          enabled: !c.busy,
          decoration: const InputDecoration(
            labelText: 'Новый мастер-пароль',
            prefixIcon: Icon(Icons.password_rounded, size: 19),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _newConfirm,
          obscureText: true,
          enabled: !c.busy,
          onSubmitted: (_) => _resetWithRecovery(),
          decoration: const InputDecoration(
            labelText: 'Повторите новый пароль',
            prefixIcon: Icon(Icons.lock_outline_rounded, size: 19),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          _ErrorBox(message: error),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: c.busy ? null : _resetWithRecovery,
          icon: c.busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.lock_reset_rounded, size: 18),
          label: const Text('Сбросить пароль и открыть'),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: c.busy
              ? null
              : () => setState(() {
                  _mode = _LockMode.password;
                  _localError = null;
                }),
          child: const Text('Назад ко входу по паролю'),
        ),
      ],
    );
  }

  Widget _buildRestore(ThemeData theme, String? error) {
    final c = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SoftIcon(icon: Icons.settings_backup_restore_rounded, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Восстановление из резервной копии',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Текущее хранилище не удаляется: перед восстановлением оно будет переименовано в папку «.pre-restore-…».',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: c.busy ? null : _pickBackup,
          icon: const Icon(Icons.folder_open_rounded, size: 18),
          label: Text(
            _backupFile == null
                ? 'Выбрать файл .drbackup'
                : 'Выбрать другой файл',
          ),
        ),
        if (_localInfo != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _localInfo!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _backupPassword,
          obscureText: true,
          enabled: !c.busy,
          onSubmitted: (_) => _restore(),
          decoration: const InputDecoration(
            labelText: 'Мастер-пароль копии',
            prefixIcon: Icon(Icons.password_rounded, size: 19),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          _ErrorBox(message: error),
        ],
        if (c.busy) ...[
          const SizedBox(height: 12),
          Text(
            c.busyLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: c.busy || _backupFile == null ? null : _restore,
          icon: const Icon(Icons.restore_rounded, size: 18),
          label: const Text('Восстановить и открыть'),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: c.busy
              ? null
              : () {
                  setState(() {
                    _mode = _LockMode.password;
                    _localError = null;
                    _localInfo = null;
                    _backupFile = null;
                  });
                  _cleanupScratch();
                },
          child: const Text('Назад ко входу по паролю'),
        ),
      ],
    );
  }
}

class _RecoveryQrScannerDialog extends StatefulWidget {
  const _RecoveryQrScannerDialog();

  @override
  State<_RecoveryQrScannerDialog> createState() =>
      _RecoveryQrScannerDialogState();
}

class _RecoveryQrScannerDialogState extends State<_RecoveryQrScannerDialog> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сканирование ключа восстановления'),
      content: SizedBox(
        width: 340,
        height: 340,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, raw);
                  return;
                }
              }
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
