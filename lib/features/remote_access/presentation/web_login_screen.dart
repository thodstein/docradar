import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// Connectivity status of the home PC server as seen by the Web client.
enum WebServerHealthStatus { checking, online, locked, offline }

/// Pure-Flutter Zero-Knowledge browser login screen (W2).
///
/// Contains no `dart:io` imports so it compiles cleanly on both Web and native
/// widget tests.
class WebLoginScreen extends StatefulWidget {
  const WebLoginScreen({
    super.key,
    required this.pinController,
    required this.passwordController,
    required this.idleMinutesChoice,
    required this.allowedIdleChoices,
    required this.onIdleChanged,
    required this.busy,
    this.error,
    this.info,
    this.serverHealth = WebServerHealthStatus.checking,
    this.serverVersion = '',
    this.onRefreshHealth,
    required this.onSubmit,
    this.onToggleTheme,
    this.isDark = true,
  });

  final TextEditingController pinController;
  final TextEditingController passwordController;
  final int idleMinutesChoice;
  final List<int> allowedIdleChoices;
  final ValueChanged<int> onIdleChanged;
  final bool busy;
  final String? error;
  final String? info;
  final WebServerHealthStatus serverHealth;
  final String serverVersion;
  final VoidCallback? onRefreshHealth;
  final VoidCallback onSubmit;
  final VoidCallback? onToggleTheme;
  final bool isDark;

  @override
  State<WebLoginScreen> createState() => _WebLoginScreenState();
}

class _WebLoginScreenState extends State<WebLoginScreen> {
  bool _obscurePin = false;
  bool _obscurePassword = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (healthLabel, healthColor, healthIcon) = switch (widget.serverHealth) {
      WebServerHealthStatus.online => (
        widget.serverVersion.isEmpty
            ? 'Домашний ПК в сети'
            : 'Домашний ПК в сети · v${widget.serverVersion}',
        DocRadarColors.trafficOk,
        Icons.verified_rounded,
      ),
      WebServerHealthStatus.locked => (
        'Хранилище заблокировано на ПК',
        DocRadarColors.trafficWarning,
        Icons.lock_clock_rounded,
      ),
      WebServerHealthStatus.offline => (
        'Домашний ПК недоступен',
        DocRadarColors.trafficOverdue,
        Icons.cloud_off_rounded,
      ),
      WebServerHealthStatus.checking => (
        'Проверка связи с ПК…',
        scheme.onSurfaceVariant,
        Icons.sync_rounded,
      ),
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.75),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                scheme.primary,
                                const Color(0xFF0A2E33),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.radar_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'DocRadar Web',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Zero-Knowledge доступ',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.onToggleTheme != null)
                          IconButton(
                            tooltip: widget.isDark
                                ? 'Светлая тема'
                                : 'Тёмная тема',
                            onPressed: widget.onToggleTheme,
                            icon: Icon(
                              widget.isDark
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: healthColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: healthColor.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(healthIcon, size: 15, color: healthColor),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              healthLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: healthColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (widget.onRefreshHealth != null)
                            InkWell(
                              onTap:
                                  widget.serverHealth ==
                                      WebServerHealthStatus.checking
                                  ? null
                                  : widget.onRefreshHealth,
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.refresh_rounded,
                                  size: 16,
                                  color: healthColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Мастер-пароль и ключ DEK расшифровываются только в оперативной памяти браузера и не передаются на сервер.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      key: const Key('web-login-pin'),
                      controller: widget.pinController,
                      obscureText: _obscurePin,
                      keyboardType: TextInputType.number,
                      enabled: !widget.busy,
                      decoration: InputDecoration(
                        labelText: 'PIN-код веб-сессии или TOTP (6 цифр)',
                        prefixIcon: const Icon(Icons.pin_rounded, size: 19),
                        suffixIcon: IconButton(
                          tooltip: _obscurePin ? 'Показать' : 'Скрыть',
                          onPressed: () =>
                              setState(() => _obscurePin = !_obscurePin),
                          icon: Icon(
                            _obscurePin
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('web-login-password'),
                      controller: widget.passwordController,
                      obscureText: _obscurePassword,
                      enabled: !widget.busy,
                      onSubmitted: (_) => widget.onSubmit(),
                      decoration: InputDecoration(
                        labelText: 'Мастер-пароль хранилища',
                        prefixIcon: const Icon(
                          Icons.password_rounded,
                          size: 19,
                        ),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword ? 'Показать' : 'Скрыть',
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: const Key('web-login-idle'),
                      initialValue:
                          widget.allowedIdleChoices.contains(
                            widget.idleMinutesChoice,
                          )
                          ? widget.idleMinutesChoice
                          : widget.allowedIdleChoices.first,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Автоблокировка вкладки',
                        prefixIcon: Icon(Icons.timer_outlined, size: 19),
                      ),
                      items: [
                        for (final v in widget.allowedIdleChoices)
                          DropdownMenuItem(
                            value: v,
                            child: Text(switch (v) {
                              3 => '3 минуты',
                              5 => '5 минут',
                              10 => '10 минут',
                              30 => '30 минут',
                              _ => '$v мин.',
                            }),
                          ),
                      ],
                      onChanged: widget.busy
                          ? null
                          : (v) {
                              if (v != null) widget.onIdleChanged(v);
                            },
                    ),
                    if (widget.error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          widget.error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                    if (widget.info != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          widget.info!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const Key('web-login-submit'),
                      onPressed: widget.busy ? null : widget.onSubmit,
                      icon: widget.busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(
                        widget.busy ? 'Расшифровка…' : 'Войти в хранилище',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: const [
                        _ZkBadge(
                          icon: Icons.memory_rounded,
                          label: 'Argon2id + AES-256-GCM в RAM',
                        ),
                        _ZkBadge(
                          icon: Icons.no_accounts_outlined,
                          label: 'Без localStorage и кэша',
                        ),
                        _ZkBadge(
                          icon: Icons.cleaning_services_outlined,
                          label: 'Очистка при закрытии вкладки',
                        ),
                      ],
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

class _ZkBadge extends StatelessWidget {
  const _ZkBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: scheme.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
