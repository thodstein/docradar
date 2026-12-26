import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../app/theme.dart';
import '../../../core/database/app_database.dart';
import '../../../core/tunnel/tunnel_state.dart';
import '../../../core/utils/clipboard_guard.dart';
import '../../../core/utils/dr_date.dart';
import '../../../ui/widgets/common.dart';
import '../../../ui/widgets/step_up_auth.dart';

/// «Настройки → Веб-доступ»: PIN, режим туннеля, QR/ссылка, Kill Switch,
/// журнал веб-сессий и кнопка «Завершить все сессии» (W2/W3, E2.3).
class WebAccessSettingsScreen extends StatefulWidget {
  const WebAccessSettingsScreen({super.key});

  @override
  State<WebAccessSettingsScreen> createState() =>
      _WebAccessSettingsScreenState();
}

class _WebAccessSettingsScreenState extends State<WebAccessSettingsScreen> {
  final _domain = TextEditingController();
  final _token = TextEditingController();
  final _port = TextEditingController();
  List<WebSession> _sessions = const [];
  bool _sessionsLoading = false;
  bool _showPin = false;
  bool _tokenLoaded = false;
  bool _initialized = false;
  String? _localError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final c = AppScope.read(context);
    _domain.text = c.settings.webAccessDomain;
    _port.text = '${c.settings.webAccessPort}';
    _loadToken();
    _loadSessions();
  }

  @override
  void dispose() {
    _domain.dispose();
    _token.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _loadToken() async {
    try {
      final token = await AppScope.read(context).readTunnelToken();
      if (!mounted) return;
      if (token.isNotEmpty) _token.text = token;
      setState(() => _tokenLoaded = true);
    } catch (_) {
      if (mounted) setState(() => _tokenLoaded = true);
    }
  }

  Future<void> _loadSessions() async {
    if (_sessionsLoading) return;
    setState(() => _sessionsLoading = true);
    try {
      final list = await AppScope.read(context).webSessions();
      if (!mounted) return;
      setState(() => _sessions = list);
    } finally {
      if (mounted) setState(() => _sessionsLoading = false);
    }
  }

  Future<void> _saveTunnelSettings(AppController c) async {
    await c.updateSettings((s) {
      s.webAccessDomain = _domain.text.trim();
      final parsedPort = int.tryParse(_port.text.trim());
      if (parsedPort != null && parsedPort >= 1024 && parsedPort <= 65535) {
        s.webAccessPort = parsedPort;
      }
    });
    // Never overwrite the stored token before the async initial load finished
    // (an empty field would otherwise delete a saved Cloudflare token).
    if (_tokenLoaded) {
      await c.saveTunnelToken(_token.text);
    }
  }

  Future<void> _start(AppController c) async {
    if (!_tokenLoaded) return;
    if (_showPin == false) setState(() => _showPin = true);
    await _saveTunnelSettings(c);
    if (!mounted) return;
    final err = await c.startWebAccess();
    if (!mounted) return;
    if (err != null) {
      setState(() => _localError = err);
    } else {
      setState(() => _localError = null);
      showSnack(context, 'Веб-доступ активен: ${c.webAccessPublicUrl ?? ''}');
    }
  }

  Future<void> _openInBrowser(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                (uri.host == '127.0.0.1' || uri.host == 'localhost')))) {
      return;
    }
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', uri.toString()]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [uri.toString()]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [uri.toString()]);
      }
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Не удалось открыть браузер автоматически.', error: true);
      }
    }
  }

  Future<void> _stop(AppController c) async {
    await c.stopWebAccess();
    if (mounted) showSnack(context, 'Веб-доступ остановлен, туннель закрыт.');
  }

  Future<void> _rotatePin(AppController c) async {
    final verified = await requestStepUp(
      context,
      reason: 'Подтвердите личность, чтобы сменить PIN веб-доступа',
      title: 'Новый PIN веб-доступа',
      message: 'Все активные веб-сессии будут завершены.',
    );
    if (!verified || !mounted) return;
    final pin = await c.rotateWebAccessPin();
    if (!mounted) return;
    setState(() => _showPin = true);
    showSnack(context, 'Новый PIN веб-сессии: $pin');
    await _loadSessions();
  }

  Future<void> _revokeAll(AppController c) async {
    final verified = await requestStepUp(
      context,
      reason: 'Подтвердите личность, чтобы завершить все веб-сессии',
      title: 'Завершить все веб-сессии?',
      message: 'Все токены браузеров будут мгновенно отозваны. Любой следующий запрос получит HTTP 401.',
    );
    if (!verified || !mounted) return;
    final n = await c.revokeAllWebSessions();
    if (!mounted) return;
    showSnack(
      context,
      n == 0 ? 'Активных веб-сессий нет.' : 'Отозвано сессий: $n.',
    );
    await _loadSessions();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final s = c.settings;
    final theme = Theme.of(context);
    final tunnel = c.tunnelState;
    final publicUrl = c.webAccessPublicUrl;
    final localUrl = c.webAccessLocalUrl;
    final link = publicUrl ?? localUrl ?? '';
    final pin = c.currentWebAccessPin;
    final tunnelColor = switch (tunnel.status) {
      TunnelStatus.online => DocRadarColors.trafficOk,
      TunnelStatus.starting => DocRadarColors.trafficWarning,
      TunnelStatus.error => DocRadarColors.trafficOverdue,
      TunnelStatus.offline => theme.colorScheme.onSurfaceVariant,
    };

    return ListView(
      padding: EdgeInsets.fromLTRB(
        MediaQuery.sizeOf(context).width >= 900 ? 28 : 16,
        24,
        MediaQuery.sizeOf(context).width >= 900 ? 28 : 16,
        36,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'Веб-доступ',
                  subtitle: 'Flutter Web-клиент и Zero-Knowledge API на этом ПК. Мастер-пароль и DEK расшифровываются только в оперативной памяти браузера; на сервер уходят только зашифрованные блобы.',
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.arrow_back_rounded, size: 17),
                      label: const Text('Назад'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'Состояние веб-доступа',
                  icon: Icons.public_rounded,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: tunnelColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.webAccessBusy
                                  ? 'Подготовка cloudflared и туннеля…'
                                  : tunnel.status == TunnelStatus.online
                                  ? '🟢 Веб-доступ активен: $publicUrl'
                                  : c.webAccessServerRunning
                                  ? '🟠 Локальный сервер активен ($localUrl) · автовосстановление туннеля (попытка ${tunnel.restartCount + 1})…'
                                  : c.webAccessKeepAlive
                                  ? '🟠 Автовосстановление веб-сервера и туннеля…'
                                  : 'Веб-доступ выключен',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Обновить сессии',
                            onPressed: _sessionsLoading ? null : _loadSessions,
                            icon: const Icon(Icons.refresh_rounded, size: 19),
                          ),
                        ],
                      ),
                      if (c.webAccessMessage != null ||
                          _localError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _localError ?? c.webAccessMessage!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                      if (localUrl != null) ...[
                        const SizedBox(height: 8),
                        SelectableText(
                          'Локальный адрес: $localUrl',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            c.isWebClientBuilt
                                ? Icons.check_circle_outline_rounded
                                : Icons.info_outline_rounded,
                            size: 16,
                            color: c.isWebClientBuilt
                                ? DocRadarColors.trafficOk
                                : DocRadarColors.trafficWarning,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              c.isWebClientBuilt
                                  ? 'Веб-клиент (Flutter Web) собран и готов к работе без CDN.'
                                  : 'Веб-клиент не найден: выполните flutter build web --release --no-web-resources-cdn.',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: c.isWebClientBuilt
                                    ? DocRadarColors.trafficOk
                                    : DocRadarColors.trafficWarning,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (link.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SelectableText(
                                    link,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontFamily: 'DocRadarMono'),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await ClipboardGuard.copy(link);
                                          if (context.mounted) {
                                            showSnack(
                                              context,
                                              'Ссылка скопирована.',
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Копировать ссылку'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await ClipboardGuard.copy(pin);
                                          if (context.mounted) {
                                            showSnack(
                                              context,
                                              'PIN веб-сессии скопирован.',
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.pin_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Копировать PIN'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await ClipboardGuard.copy(
                                            'DocRadar Web: $link\nPIN веб-сессии: $pin',
                                          );
                                          if (context.mounted) {
                                            showSnack(
                                              context,
                                              'Ссылка и PIN скопированы.',
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.share_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Ссылка + PIN'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => _openInBrowser(link),
                                        icon: const Icon(
                                          Icons.open_in_browser_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Открыть в браузере'),
                                      ),
                                      FilledButton.tonalIcon(
                                        onPressed: () => _stop(c),
                                        icon: const Icon(
                                          Icons.power_settings_new_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'Остановить веб-доступ',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'HTTPS: туннель cloudflared/Tailscale публикует только локальный $localUrl. При остановке процесс туннеля немедленно завершается.',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (publicUrl != null) ...[
                              const SizedBox(width: 16),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: QrImageView(
                                  data: publicUrl,
                                  size: 132,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'PIN и режим публикации',
                  icon: Icons.settings_ethernet_rounded,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _showPin
                                  ? 'PIN веб-сессии: $pin'
                                  : 'PIN веб-сессии скрыт (6 цифр)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontFamily: 'DocRadarMono',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: _showPin ? 'Скрыть PIN' : 'Показать PIN',
                            onPressed: () =>
                                setState(() => _showPin = !_showPin),
                            icon: Icon(
                              _showPin
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 19,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _rotatePin(c),
                            icon: const Icon(Icons.autorenew_rounded, size: 16),
                            label: const Text('Новый PIN'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: c.webTotpEnabled,
                        onChanged: (v) async {
                          if (v) {
                            await c.enableWebTotp();
                            if (context.mounted) {
                              showSnack(
                                context,
                                'TOTP включён: добавьте QR-код в Google Authenticator или KeePassXC.',
                              );
                            }
                          } else {
                            await c.disableWebTotp();
                            if (context.mounted) {
                              showSnack(context, 'TOTP отключён.');
                            }
                          }
                        },
                        title: const Text(
                          'Вход по TOTP (Google Authenticator / KeePassXC)',
                        ),
                        subtitle: const Text(
                          'Дополнительный одноразовый 6-значный код (RFC 6238, шаг 30 с). Секрет хранится только в защищённом хранилище ОС.',
                        ),
                      ),
                      if (c.webTotpEnabled &&
                          (c.currentWebTotpUri ?? '').isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: QrImageView(
                                data: c.currentWebTotpUri!,
                                size: 108,
                                backgroundColor: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Отсканируйте QR-код в приложении-аутентификаторе:',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          final sec =
                                              c.currentWebTotpSecret ?? '';
                                          if (sec.isEmpty) return;
                                          await ClipboardGuard.copy(sec);
                                          if (context.mounted) {
                                            showSnack(
                                              context,
                                              'Секрет TOTP скопирован.',
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 15,
                                        ),
                                        label: const Text('Копировать секрет'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          final verified = await requestStepUp(
                                            context,
                                            reason:
                                                'Подтвердите личность, чтобы обновить секрет TOTP',
                                            title: 'Новый секрет TOTP',
                                            message:
                                                'Потребуется заново отсканировать QR-код в приложении-аутентификаторе.',
                                          );
                                          if (!verified || !context.mounted) {
                                            return;
                                          }
                                          await c.rotateWebTotpSecret();
                                          if (context.mounted) {
                                            showSnack(
                                              context,
                                              'Секрет TOTP обновлён.',
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.autorenew_rounded,
                                          size: 15,
                                        ),
                                        label: const Text('Обновить секрет'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          DropdownButton<String>(
                            value:
                                const {
                                  'quick',
                                  'named',
                                  'tailscale',
                                }.contains(s.webAccessMode)
                                ? s.webAccessMode
                                : 'quick',
                            items: const [
                              DropdownMenuItem(
                                value: 'quick',
                                child: Text('Cloudflare Quick Tunnel (1 клик)'),
                              ),
                              DropdownMenuItem(
                                value: 'named',
                                child: Text(
                                  'Cloudflare Named Tunnel (свой домен)',
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'tailscale',
                                child: Text('Tailscale Funnel'),
                              ),
                            ],
                            onChanged: (v) => c.updateSettings(
                              (x) => x.webAccessMode = v ?? 'quick',
                            ),
                          ),
                          DropdownButton<int>(
                            value:
                                const {
                                  3,
                                  5,
                                  10,
                                  30,
                                }.contains(s.webIdleTimeoutMinutes)
                                ? s.webIdleTimeoutMinutes
                                : 10,
                            items: const [
                              DropdownMenuItem(
                                value: 3,
                                child: Text('Автоблокировка 3 мин'),
                              ),
                              DropdownMenuItem(
                                value: 5,
                                child: Text('Автоблокировка 5 мин'),
                              ),
                              DropdownMenuItem(
                                value: 10,
                                child: Text('Автоблокировка 10 мин'),
                              ),
                              DropdownMenuItem(
                                value: 30,
                                child: Text('Автоблокировка 30 мин'),
                              ),
                            ],
                            onChanged: (v) => c.updateSettings(
                              (x) => x.webIdleTimeoutMinutes = v ?? 10,
                            ),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: s.webAccessEnabled,
                        onChanged: (v) =>
                            c.updateSettings((x) => x.webAccessEnabled = v),
                        title: const Text('Автозапуск веб-доступа при входе'),
                        subtitle: const Text(
                          'Автоматически поднимает локальный сервер и выбранный туннель сразу после разблокировки хранилища.',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: _port,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Локальный порт',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.webAccessMode == 'named'
                                  ? 'Режим постоянного домена Cloudflare Named Tunnel.'
                                  : s.webAccessMode == 'tailscale'
                                  ? 'Режим Tailscale Funnel (требуется установленный и авторизованный Tailscale).'
                                  : 'Режим «1 клик»: без домена, токена, регистрации и настройки роутера.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (s.webAccessMode == 'quick') ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: const Text(
                            'Режим «1 клик» (Cloudflare Quick Tunnel): работает сразу без домена, токена, регистрации и настройки роутера. Публичная HTTPS-ссылка и 6-значный PIN создаются автоматически.',
                            style: TextStyle(height: 1.35),
                          ),
                        ),
                      ] else if (s.webAccessMode == 'named') ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _domain,
                          decoration: const InputDecoration(
                            labelText: 'Домен Named Tunnel (например, docs.example.ru)',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _token,
                          obscureText: true,
                          enabled: _tokenLoaded,
                          decoration: const InputDecoration(
                            labelText: 'Cloudflare Tunnel Token (хранится в защищённом хранилище ОС)',
                            prefixIcon: Icon(Icons.vpn_key_outlined, size: 19),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: const Text(
                            'Tailscale Funnel опубликует локальный сервер на постоянном адресе *.ts.net. Убедитесь, что служба Tailscale установлена и вы вошли в свой tailnet.',
                            style: TextStyle(height: 1.35),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: c.webAccessBusy || !_tokenLoaded
                                ? null
                                : () => _start(c),
                            icon: c.webAccessBusy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.language_rounded, size: 18),
                            label: Text(
                              c.webAccessBusy
                                  ? 'Подключение…'
                                  : 'Включить веб-доступ',
                            ),
                          ),
                          OutlinedButton.icon(
                            // Kill Switch stays available while the tunnel is
                            // starting or reconnecting.
                            onPressed:
                                c.webAccessActive
                                ? () => _stop(c)
                                : null,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: DocRadarColors.trafficOverdue,
                            ),
                            icon: const Icon(
                              Icons.power_settings_new_rounded,
                              size: 17,
                            ),
                            label: const Text('Kill Switch'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'При первом запуске cloudflared.exe автоматически скачивается с GitHub Releases и проверяется по SHA-256. Сервер и туннель работают постоянно до ручной остановки: супервизор проверяет локальный сервер каждые 15 с, а туннель — каждые 30 с, перезапуская их при сбое (2с → 5с → 15с → 30с). Для режима Tailscale он должен быть установлен и авторизован в системе.',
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
                  title: 'Журнал веб-сессий',
                  subtitle: 'Последние 20 сессий браузеров. «Завершить все сессии» мгновенно отзывает все токены — любой следующий запрос получит HTTP 401.',
                  icon: Icons.devices_rounded,
                  trailing: FilledButton.tonalIcon(
                    onPressed: _sessionsLoading ? null : () => _revokeAll(c),
                    icon: const Icon(Icons.logout_rounded, size: 17),
                    label: const Text('Завершить все сессии'),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_sessions.isEmpty && !_sessionsLoading)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            'Сессий пока не было.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      for (final session in _sessions) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                session.isRevoked == 1
                                    ? Icons.block_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: 18,
                                color: session.isRevoked == 1
                                    ? theme.colorScheme.onSurfaceVariant
                                    : DocRadarColors.trafficOk,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${session.isRevoked == 1 ? 'Отозвана' : 'Активна'} · IP ${session.clientIp.isEmpty ? '—' : session.clientIp}',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Вход: ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(session.createdAt))} · активность: ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(session.lastSeenAt))}',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                    if (session.userAgent.trim().isNotEmpty)
                                      Text(
                                        session.userAgent.trim(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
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
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                      ],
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
