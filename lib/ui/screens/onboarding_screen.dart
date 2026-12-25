import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../services/sync/sync_client.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  String? _localError;
  String? _recoveryKey;
  bool _showJoin = false;
  final _joinCode = TextEditingController();
  final _joinPassword = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    _joinCode.dispose();
    _joinPassword.dispose();
    super.dispose();
  }

  int get _strength {
    final p = _password.text;
    var score = 0;
    if (p.length >= 8) score++;
    if (p.length >= 12) score++;
    if (RegExp(r'[A-ZА-ЯЁ]').hasMatch(p) && RegExp(r'[a-zа-яё]').hasMatch(p))
      score++;
    if (RegExp(r'\d').hasMatch(p)) score++;
    if (RegExp(r'[^A-Za-zА-Яа-яЁ0-9]').hasMatch(p)) score++;
    return score;
  }

  Future<void> _quickStart() async {
    final controller = AppScope.read(context);
    setState(() => _localError = null);
    final ok = await controller.quickStartVault();
    if (!mounted) return;
    if (!ok) {
      setState(
        () => _localError =
            controller.errorMessage ?? 'Не удалось запустить быстрый старт.',
      );
    }
  }

  Future<void> _create() async {
    final controller = AppScope.read(context);
    final p = _password.text;
    final c = _confirm.text;
    setState(() => _localError = null);
    if (p.length < 8) {
      setState(
        () =>
            _localError = 'Мастер-пароль должен содержать минимум 8 символов.',
      );
      return;
    }
    if (p != c) {
      setState(() => _localError = 'Пароли не совпадают.');
      return;
    }
    final key = await controller.createVault(p);
    if (!mounted) return;
    if (key != null) {
      setState(() => _recoveryKey = key);
    } else {
      setState(
        () => _localError =
            controller.errorMessage ?? 'Не удалось создать хранилище.',
      );
    }
  }

  Future<void> _scanQr() async {
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => const _QrPairScannerDialog(),
    );
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    setState(() {
      _joinCode.text = raw.trim();
      _localError = null;
    });
  }

  Future<void> _join() async {
    final controller = AppScope.read(context);
    final link = PairingLink.tryParse(_joinCode.text);
    setState(() => _localError = null);
    if (link == null) {
      setState(
        () => _localError =
            'Некорректный QR-код или ссылка сопряжения компьютера.',
      );
      return;
    }
    if (_joinPassword.text.length < 8) {
      setState(
        () => _localError = 'Придумайте мастер-пароль для этого устройства (минимум 8 символов).',
      );
      return;
    }
    final key = await controller.joinVaultFromPairing(
      link: link,
      masterPassword: _joinPassword.text,
    );
    if (!mounted) return;
    if (key == null) {
      setState(
        () => _localError =
            controller.errorMessage ?? 'Не удалось присоединиться к хранилищу.',
      );
    } else {
      setState(() {
        _recoveryKey = key;
        _showJoin = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final pendingKey = _recoveryKey ?? controller.onboardingRecoveryKey;
    if (pendingKey != null)
      return _RecoveryKeyStep(keyValue: pendingKey, controller: controller);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 860;
                  final narrow = constraints.maxWidth < 700;
                  final intro = _IntroPanel(
                    onJoin: () => setState(() => _showJoin = !_showJoin),
                    compact: narrow,
                  );
                  final form = _showJoin
                      ? _buildJoinCard(controller)
                      : _buildCreateCard(controller);
                  if (!wide) {
                    if (narrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [form, const SizedBox(height: 20), intro],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [intro, const SizedBox(height: 20), form],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: intro),
                      const SizedBox(width: 36),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: form,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreateCard(AppController controller) {
    final theme = Theme.of(context);
    final strength = _strength;
    final strengthLabel = [
      'Слишком простой',
      'Слабый',
      'Средний',
      'Хороший',
      'Надёжный',
      'Отличный',
    ][strength.clamp(0, 5)];
    final strengthColor = strength <= 1
        ? theme.colorScheme.error
        : (strength <= 3
              ? DocRadarColors.trafficWarning
              : DocRadarColors.trafficOk);
    return SectionCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Создайте хранилище', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Мастер-пароль шифрует ключ хранилища (Argon2id). Он нигде не хранится и не может быть восстановлен без ключа восстановления.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _password,
            obscureText: _obscure,
            autofocus: true,
            enabled: !controller.busy,
            onChanged: (_) => setState(() {}),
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
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: strength / 5,
                    minHeight: 5,
                    color: strengthColor,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                strengthLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: strengthColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _confirm,
            obscureText: _obscure,
            enabled: !controller.busy,
            onSubmitted: (_) => _create(),
            decoration: const InputDecoration(
              labelText: 'Повторите пароль',
              prefixIcon: Icon(Icons.lock_outline_rounded, size: 19),
            ),
          ),
          if (_localError != null) ...[
            const SizedBox(height: 12),
            _InlineError(message: _localError!),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: controller.busy ? null : _create,
            icon: controller.busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.shield_rounded, size: 18),
            label: Text(controller.busy ? 'Создание…' : 'Создать хранилище'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('onboarding-quickstart-button'),
            onPressed: controller.busy ? null : _quickStart,
            icon: const Icon(Icons.rocket_launch_rounded, size: 18),
            label: const Text('Быстрый старт без ввода данных'),
          ),
          const SizedBox(height: 8),
          Text(
            'Быстрый старт создаст зашифрованное хранилище, заполнит папки Архива, умные папки, правила автосортировки, досье и примеры документов, а на ПК подготовит удалённый веб-доступ в 1 клик. Мастер-пароль и ключ восстановления можно задать позже в Настройках.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJoinCard(AppController controller) {
    final theme = Theme.of(context);
    return SectionCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Присоединиться к хранилищу', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Откройте DocRadar на компьютере → «Синхронизация» → «Подключить устройство» и вставьте ссылку из QR-кода.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: controller.busy ? null : _scanQr,
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text('Сканировать QR-код камерой'),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _joinCode,
            enabled: !controller.busy,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(
              labelText: 'Ссылка сопряжения (docradar://pair?…)',
              prefixIcon: Icon(Icons.qr_code_2_rounded, size: 19),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _joinPassword,
            obscureText: true,
            enabled: !controller.busy,
            decoration: const InputDecoration(
              labelText: 'Мастер-пароль для этого устройства',
              prefixIcon: Icon(Icons.password_rounded, size: 19),
            ),
          ),
          if (_localError != null) ...[
            const SizedBox(height: 12),
            _InlineError(message: _localError!),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: controller.busy ? null : _join,
            icon: controller.busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link_rounded, size: 18),
            label: Text(controller.busy ? 'Сопряжение…' : 'Сопрячь и открыть'),
          ),
        ],
      ),
    );
  }
}

class _IntroPanel extends StatelessWidget {
  const _IntroPanel({required this.onJoin, this.compact = false});
  final VoidCallback onJoin;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [theme.colorScheme.primary, const Color(0xFF0A2E33)],
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.radar_rounded,
                color: Colors.white,
                size: 28,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DocRadar',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  Text(
                    'Локальный радар сроков документов',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: compact ? 14 : 22),
        if (!compact) ...[
          Text(
            'Все документы под контролем.\nТолько на ваших устройствах.',
            style: theme.textTheme.displaySmall?.copyWith(
              height: 1.12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'DocRadar не использует облако, аналитику и внешние сервисы. Сканы и PDF распознаются офлайн, а сроки подсвечиваются светофором до того, как станет поздно.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: const [
              _FeatureChip(
                icon: Icons.enhanced_encryption_rounded,
                text: 'SQLCipher + AES-256-GCM',
              ),
              _FeatureChip(
                icon: Icons.document_scanner_outlined,
                text: 'Офлайн-OCR на устройстве',
              ),
              _FeatureChip(
                icon: Icons.traffic_rounded,
                text: 'Светофор сроков и календарь РФ',
              ),
              _FeatureChip(
                icon: Icons.wifi_tethering_rounded,
                text: 'Синхронизация по Wi-Fi без облака',
              ),
              _FeatureChip(
                icon: Icons.edit_off_rounded,
                text: 'Безопасное вычёркивание в экспорте',
              ),
              _FeatureChip(
                icon: Icons.flash_on_rounded,
                text: 'Panic Lock по Ctrl+Shift+L',
              ),
            ],
          ),
        ] else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const [
              _FeatureChip(
                icon: Icons.enhanced_encryption_rounded,
                text: 'SQLCipher + AES-256-GCM',
              ),
              _FeatureChip(
                icon: Icons.document_scanner_outlined,
                text: 'Офлайн-OCR на устройстве',
              ),
              _FeatureChip(
                icon: Icons.traffic_rounded,
                text: 'Светофор сроков',
              ),
            ],
          ),
        ],
        SizedBox(height: compact ? 14 : 22),
        TextButton.icon(
          onPressed: onJoin,
          icon: const Icon(Icons.link_rounded, size: 18),
          label: const Text('У меня уже есть хранилище на компьютере'),
        ),
      ],
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.6),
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

class _RecoveryKeyStep extends StatefulWidget {
  const _RecoveryKeyStep({required this.keyValue, required this.controller});
  final String keyValue;
  final AppController controller;

  @override
  State<_RecoveryKeyStep> createState() => _RecoveryKeyStepState();
}

class _RecoveryKeyStepState extends State<_RecoveryKeyStep> {
  bool _saved = false;
  bool _copied = false;
  bool _downloaded = false;
  bool _downloadedPdf = false;

  Future<void> _downloadPdf() async {
    try {
      final bytes = await widget.controller.buildRecoverySheetPdf(
        widget.keyValue,
      );
      final ok = await saveBytesInteractive(
        fileName: 'DocRadar-recovery-sheet.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Сохранить лист экстренного доступа (PDF + QR)',
      );
      if (ok && mounted) setState(() => _downloadedPdf = true);
    } catch (_) {}
  }

  Future<void> _download() async {
    try {
      final dir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Куда сохранить ключ восстановления',
      );
      if (dir == null) return;
      final file = File(
        '$dir${Platform.pathSeparator}DocRadar-recovery-key.txt',
      );
      await file.writeAsString(
        'DocRadar — ключ восстановления\n\n${widget.keyValue}\n\nХраните этот файл отдельно от устройства. Любой, кто получит ключ и доступ к файлам хранилища, сможет расшифровать документы.\n',
        flush: true,
      );
      if (mounted) setState(() => _downloaded = true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = widget.keyValue.split(RegExp(r'\s+'));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SectionCard(
                padding: const EdgeInsets.all(26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        SoftIcon(
                          icon: Icons.key_rounded,
                          color: DocRadarColors.trafficWarning,
                          size: 42,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ключ восстановления',
                                style: theme.textTheme.titleLarge,
                              ),
                              Text(
                                'Показывается один раз. Сохраните его сейчас.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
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
                      'Ключ восстановления состоит из 24 слов${words.length == 24 ? '' : ' (сейчас слов: ${words.length})'}. Это единственный способ открыть хранилище, если вы забудете мастер-пароль. DocRadar не хранит копию ключа и не может его восстановить.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 16),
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
                          onPressed: _download,
                          icon: Icon(
                            _downloaded
                                ? Icons.check_rounded
                                : Icons.download_rounded,
                            size: 17,
                          ),
                          label: Text(
                            _downloaded ? 'Файл сохранён' : 'Сохранить в файл',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _downloadPdf,
                          icon: Icon(
                            _downloadedPdf
                                ? Icons.check_rounded
                                : Icons.picture_as_pdf_outlined,
                            size: 17,
                          ),
                          label: Text(
                            _downloadedPdf
                                ? 'PDF-лист сохранён'
                                : 'PDF-лист с QR (для печати)',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            await ClipboardGuard.copy(widget.keyValue);
                            if (mounted) setState(() => _copied = true);
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Скопировано в буфер. Вставьте ключ в менеджер паролей или надёжное место.',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.password_rounded, size: 17),
                          label: const Text('Копировать для менеджера паролей'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _saved = !_saved),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Checkbox(
                              value: _saved,
                              onChanged: (v) =>
                                  setState(() => _saved = v ?? false),
                            ),
                            const Expanded(
                              child: Text(
                                'Я сохранил ключ восстановления в надёжном месте и понимаю, что без него доступ будет утерян.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: !_saved
                          ? null
                          : () {
                              if (widget.controller.isUnlocked) {
                                widget.controller.acknowledgeRecoveryKey();
                              } else {
                                widget.controller.retryInit();
                              }
                            },
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      label: Text(
                        widget.controller.isUnlocked
                            ? 'Хранилище создано — перейти в приложение'
                            : 'Продолжить',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Camera QR scanner for the `docradar://pair?...` code shown on the PC.
/// Closes with the decoded string once a matching barcode is recognised.
class _QrPairScannerDialog extends StatefulWidget {
  const _QrPairScannerDialog();

  @override
  State<_QrPairScannerDialog> createState() => _QrPairScannerDialogState();
}

class _QrPairScannerDialogState extends State<_QrPairScannerDialog> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final link = PairingLink.tryParse(raw);
      if (link == null) continue;
      _done = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Сканируйте QR-код с компьютера',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Наведите камеру на QR-код из раздела «Синхронизация». Код действует 2 минуты.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => _controller.toggleTorch(),
                    child: const Text('Фонарик'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Отмена'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
