import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../../../app/scope.dart';
import '../../../../core/archive/on_demand/endpoint_resolver.dart';

/// Header badge: 🟢 LAN / 🔵 VPN / 🟣 Mirror / ⚪ Offline.
/// Tap forces an immediate EndpointResolver probe cascade. On Android, when
/// the PC is offline and its MAC is known from QR pairing, a Wake-on-LAN
/// button appears next to the badge.
class PcConnectionBadge extends StatelessWidget {
  const PcConnectionBadge({
    super.key,
    this.compact = false,
    this.forceWakeButton = false,
  });

  final bool compact;
  final bool forceWakeButton;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final endpoint = controller.pcEndpoint;
    final theme = Theme.of(context);
    final (label, color, icon) = switch (endpoint.transport) {
      EndpointTransport.lan => (
        'ПК в сети (LAN)',
        const Color(0xFF15803D),
        Icons.wifi_rounded,
      ),
      EndpointTransport.vpn => (
        'ПК в сети (VPN)',
        const Color(0xFF1D4ED8),
        Icons.vpn_lock_rounded,
      ),
      EndpointTransport.mirror => (
        'ПК: зеркало',
        const Color(0xFF6D28D9),
        Icons.cloud_sync_rounded,
      ),
      EndpointTransport.offline => (
        'ПК офлайн',
        theme.colorScheme.onSurfaceVariant,
        Icons.cloud_off_rounded,
      ),
    };
    final showWake =
        (forceWakeButton || (!kIsWeb && Platform.isAndroid)) &&
        endpoint.transport == EndpointTransport.offline;
    final badge = Tooltip(
      message: 'Проверить связь с ПК (LAN 800 мс → VPN → зеркало)',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: controller.pcChecking
            ? null
            : () async {
                await controller.refreshPcConnection();
              },
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: compact ? 4 : 6,
          ),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (controller.pcChecking)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: color,
                  ),
                )
              else
                Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!showWake) return badge;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: badge),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.maybeOf(context);
            final err = await controller.wakePc();
            if (messenger != null && context.mounted) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    err ?? 'Magic Packet отправлен: ПК должен включиться в течение 30–60 секунд.',
                  ),
                ),
              );
            }
          },
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.power_settings_new_rounded, size: 15),
          label: const Text('Разбудить ПК (WoL)'),
        ),
      ],
    );
  }
}
