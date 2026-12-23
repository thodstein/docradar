import 'dart:async';

import 'endpoint_resolver.dart';

/// Periodically probes the primary PC endpoint cascade
/// (LAN 800 ms → personal VPN → encrypted mirror) and reports status changes
/// for the Archive header badge. Pure offline; emits only local state.
class PcStatusMonitor {
  PcStatusMonitor({
    EndpointResolver? resolver,
    Future<EndpointResolver> Function()? resolverProvider,
    this.interval = const Duration(seconds: 20),
    void Function(ResolvedEndpoint endpoint)? onChanged,
  }) : assert(resolver != null || resolverProvider != null),
       _resolverProvider = resolverProvider ?? (() async => resolver!),
       _onChanged = onChanged;

  final Future<EndpointResolver> Function() _resolverProvider;
  final Duration interval;
  final void Function(ResolvedEndpoint endpoint)? _onChanged;

  ResolvedEndpoint endpoint = const ResolvedEndpoint(
    transport: EndpointTransport.offline,
  );
  Timer? _timer;
  bool _checking = false;
  bool _disposed = false;

  bool get isChecking => _checking;

  String get labelRu => switch (endpoint.transport) {
    EndpointTransport.lan => 'ПК в сети (LAN)',
    EndpointTransport.vpn => 'ПК в сети (VPN)',
    EndpointTransport.mirror => 'ПК: зеркало',
    EndpointTransport.offline => 'ПК офлайн',
  };

  Future<ResolvedEndpoint> checkNow() async {
    if (_disposed) return endpoint;
    if (_checking) return endpoint;
    _checking = true;
    try {
      final resolver = await _resolverProvider();
      if (_disposed) return endpoint;
      final resolved = await resolver.resolvePrimaryVault();
      if (_disposed) return endpoint;
      endpoint = resolved;
      _onChanged?.call(resolved);
      return resolved;
    } catch (_) {
      if (_disposed) return endpoint;
      if (endpoint.transport != EndpointTransport.offline) {
        endpoint = const ResolvedEndpoint(transport: EndpointTransport.offline);
        _onChanged?.call(endpoint);
      }
      return endpoint;
    } finally {
      _checking = false;
    }
  }

  void start() {
    if (_disposed) return;
    _timer ??= Timer.periodic(interval, (_) {
      unawaited(checkNow());
    });
    unawaited(checkNow());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    stop();
  }
}
