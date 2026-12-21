import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/services.dart' show MissingPluginException;

import '../../core/utils/safe_log.dart';

/// A DocRadar sync server found on the local network via mDNS
/// (`_docradar._tcp`).
class SyncDiscoveredDevice {
  const SyncDiscoveredDevice({
    required this.name,
    required this.host,
    required this.port,
    this.vaultId,
    this.deviceId,
    this.certFingerprintSha256,
  });

  /// Advertised device name (shown to the user).
  final String name;

  /// Reachable host (IPv4 preferred, otherwise hostname or IPv6).
  final String host;
  final int port;

  /// Vault id from the TXT record, when present.
  final String? vaultId;

  /// Device id from the TXT record, when present.
  final String? deviceId;

  /// TLS certificate SHA-256 fingerprint from the TXT record, when present.
  /// Informational only: pairing trust always comes from the QR code.
  final String? certFingerprintSha256;

  @override
  String toString() => '$name ($host:$port)';
}

/// Publishes this device's sync server and discovers other DocRadar devices
/// on the local network using DNS-SD (`bonsoir`) with the `_docradar._tcp`
/// service type (spec §9.1). All failures (platform without the plugin,
/// missing permissions, etc.) are swallowed and reported as "nothing found"
/// so the manual `IP:port` flow always remains available as a fallback.
class SyncDiscoveryService {
  static const String serviceType = '_docradar._tcp';
  static const String attributeVault = 'vault';
  static const String attributeDevice = 'device';
  static const String attributeFingerprint = 'fp';

  BonsoirBroadcast? _broadcast;
  StreamSubscription<BonsoirBroadcastEvent>? _broadcastSub;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;
  bool _discoveryUnavailable = false;

  bool get isBroadcasting => _broadcast != null;

  /// Starts advertising the running sync server. Returns `true` when the
  /// broadcast started.
  Future<bool> startBroadcast({
    required String deviceName,
    required int port,
    required String vaultId,
    required String deviceId,
    String? certFingerprintSha256,
  }) async {
    await stopBroadcast();
    if (port <= 0) return false;
    try {
      final name = _sanitizeName(deviceName);
      final service = BonsoirService(
        name: name,
        type: serviceType,
        port: port,
        attributes: <String, String>{
          attributeVault: vaultId,
          attributeDevice: deviceId,
          if (certFingerprintSha256 != null && certFingerprintSha256.isNotEmpty) attributeFingerprint: certFingerprintSha256.toLowerCase(),
        },
      );
      final broadcast = BonsoirBroadcast(service: service, printLogs: false);
      await broadcast.initialize();
      _broadcastSub = broadcast.eventStream?.listen(
        (event) {
          if (event is BonsoirBroadcastNameAlreadyExistsEvent) {
            SafeLog.warn('mDNS name already in use; service was renamed', name: 'sync');
          }
        },
        onError: (Object _) {},
      );
      await broadcast.start();
      _broadcast = broadcast;
      SafeLog.info('mDNS broadcast started', name: 'sync');
      return true;
    } catch (_) {
      await stopBroadcast();
      SafeLog.warn('mDNS broadcast unavailable', name: 'sync');
      return false;
    }
  }

  Future<void> stopBroadcast() async {
    final sub = _broadcastSub;
    final broadcast = _broadcast;
    _broadcastSub = null;
    _broadcast = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await broadcast?.stop();
    } catch (_) {}
  }

  /// Stops an in-flight [discover] call, if any.
  Future<void> stopDiscovery() async {
    final sub = _discoverySub;
    final discovery = _discovery;
    _discoverySub = null;
    _discovery = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await discovery?.stop();
    } catch (_) {}
  }

  /// Scans the local network for [_docradar._tcp] services for [timeout] and
  /// returns the resolved devices. Never throws.
  Future<List<SyncDiscoveredDevice>> discover({Duration timeout = const Duration(seconds: 4)}) async {
    if (_discoveryUnavailable) return const [];
    await stopDiscovery();
    final found = <String, SyncDiscoveredDevice>{};
    BonsoirDiscovery? discovery;
    StreamSubscription<BonsoirDiscoveryEvent>? sub;
    try {
      discovery = BonsoirDiscovery(type: serviceType, printLogs: false);
      final active = discovery;
      await active.initialize().timeout(timeout);
      sub = active.eventStream?.listen(
        (event) {
          switch (event) {
            case BonsoirDiscoveryServiceFoundEvent(:final service):
              if (service.port <= 0) break;
              if (_addressFor(service) == null) {
                // Found services carry no address yet; resolve them.
                unawaited(service.resolve(active.serviceResolver).catchError((Object _) {}));
              } else {
                _remember(found, service);
              }
            case BonsoirDiscoveryServiceResolvedEvent(:final service):
            case BonsoirDiscoveryServiceUpdatedEvent(:final service):
              _remember(found, service);
            case BonsoirDiscoveryServiceLostEvent(:final service):
              found.remove(_dedupeKey(service));
            default:
              break;
          }
        },
        onError: (Object _) {},
      );
      _discovery = active;
      _discoverySub = sub;
      await active.start().timeout(timeout);
      await Future<void>.delayed(timeout);
    } catch (e) {
      // Missing plugin means the platform implementation is absent in this
      // build (e.g. unit tests or an unsupported platform): do not retry.
      if (e is MissingPluginException || e is UnimplementedError) {
        _discoveryUnavailable = true;
      }
      SafeLog.warn('mDNS discovery unavailable', name: 'sync');
    } finally {
      final currentSub = _discoverySub;
      final currentDiscovery = _discovery;
      _discoverySub = null;
      _discovery = null;
      if (identical(currentSub, sub) || sub != null) {
        try {
          await sub?.cancel();
        } catch (_) {}
      }
      if (currentDiscovery != null) {
        try {
          await currentDiscovery.stop();
        } catch (_) {}
      } else if (discovery != null) {
        try {
          await discovery.stop();
        } catch (_) {}
      }
    }
    final list = found.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Releases broadcasts and subscriptions. Safe to call repeatedly.
  Future<void> dispose() async {
    await stopDiscovery();
    await stopBroadcast();
  }

  static void _remember(Map<String, SyncDiscoveredDevice> found, BonsoirService service) {
    final device = _fromService(service);
    if (device == null) return;
    found[_dedupeKey(service)] = device;
  }

  static String _dedupeKey(BonsoirService service) => '${service.type}|${service.name}';

  static SyncDiscoveredDevice? _fromService(BonsoirService service) {
    final host = _addressFor(service);
    if (host == null || service.port <= 0) return null;
    final attrs = service.attributes;
    final vault = attrs[attributeVault] ?? attrs[attributeVault.toLowerCase()];
    final device = attrs[attributeDevice] ?? attrs[attributeDevice.toLowerCase()];
    final fp = attrs[attributeFingerprint] ?? attrs[attributeFingerprint.toLowerCase()];
    return SyncDiscoveredDevice(
      name: _sanitizeName(service.name),
      host: host,
      port: service.port,
      vaultId: (vault == null || vault.isEmpty) ? null : vault,
      deviceId: (device == null || device.isEmpty) ? null : device,
      certFingerprintSha256: (fp == null || fp.isEmpty) ? null : fp.toLowerCase(),
    );
  }

  static String? _addressFor(BonsoirService service) {
    // Prefer IPv4: it is what paired devices' `lastKnownIp` expects and it
    // avoids link-local IPv6 zone identifiers.
    for (final addr in service.hostAddresses) {
      final normalized = _stripZone(addr);
      final parsed = InternetAddress.tryParse(normalized);
      if (parsed != null && parsed.type == InternetAddressType.IPv4) return normalized;
    }
    final hostname = service.hostname?.trim();
    if (hostname != null && hostname.isNotEmpty) return _stripZone(hostname);
    for (final addr in service.hostAddresses) {
      final normalized = _stripZone(addr);
      if (normalized.isEmpty) continue;
      final parsed = InternetAddress.tryParse(normalized);
      if (parsed != null && parsed.type == InternetAddressType.IPv6) return '[$normalized]';
      return normalized;
    }
    return null;
  }

  static String _stripZone(String address) {
    final index = address.indexOf('%');
    return (index < 0 ? address : address.substring(0, index)).trim();
  }

  static String _sanitizeName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
    if (cleaned.endsWith('.')) return cleaned.substring(0, cleaned.length - 1).trim();
    return cleaned.isEmpty ? 'DocRadar' : cleaned;
  }
}
