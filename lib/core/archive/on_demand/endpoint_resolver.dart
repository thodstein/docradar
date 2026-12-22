import 'dart:async';

enum EndpointTransport { lan, vpn, mirror, offline }

class ResolvedEndpoint {
  const ResolvedEndpoint({
    required this.transport,
    this.baseUri,
    this.pinnedCertSha256,
    this.latencyMs,
  });

  final EndpointTransport transport;
  final Uri? baseUri;
  final String? pinnedCertSha256;
  final int? latencyMs;

  bool get isOnline => transport != EndpointTransport.offline;
}

class EndpointCandidate {
  const EndpointCandidate({
    required this.uri,
    required this.transport,
    this.pinnedCertSha256,
  });
  final Uri uri;
  final EndpointTransport transport;
  final String? pinnedCertSha256;
}

typedef EndpointProbe = Future<bool> Function(
  Uri uri,
  String? pinnedCertSha256,
);

/// Cascade: LAN (800 ms budget) → personal VPN → fallback mirror → offline.
/// Probes are injectable so tests never touch real sockets; in production the
/// app can pass the existing pinned TLS probe.
class EndpointResolver {
  EndpointResolver({
    required this.lanCandidates,
    required this.vpnCandidates,
    required this.mirrorCandidates,
    required this.probe,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final List<EndpointCandidate> lanCandidates;
  final List<EndpointCandidate> vpnCandidates;
  final List<EndpointCandidate> mirrorCandidates;
  final EndpointProbe probe;
  final DateTime Function() _now;

  Future<ResolvedEndpoint> resolvePrimaryVault({
    Duration lanTimeout = const Duration(milliseconds: 800),
    Duration vpnTimeout = const Duration(milliseconds: 1200),
  }) async {
    final lan = await _raceCascade(
      lanCandidates,
      EndpointTransport.lan,
      lanTimeout,
    );
    if (lan != null) return lan;
    final vpn = await _raceCascade(
      vpnCandidates,
      EndpointTransport.vpn,
      vpnTimeout,
    );
    if (vpn != null) return vpn;
    final mirror = await _raceCascade(
      mirrorCandidates,
      EndpointTransport.mirror,
      const Duration(milliseconds: 800),
    );
    if (mirror != null) return mirror;
    return const ResolvedEndpoint(transport: EndpointTransport.offline);
  }

  Future<ResolvedEndpoint?> _raceCascade(
    List<EndpointCandidate> candidates,
    EndpointTransport transport,
    Duration timeout,
  ) async {
    if (candidates.isEmpty) return null;
    final started = _now().millisecondsSinceEpoch;
    final completer = Completer<ResolvedEndpoint?>();
    var pending = candidates.length;
    for (final candidate in candidates) {
      () async {
        try {
          final ok = await probe(candidate.uri, candidate.pinnedCertSha256);
          if (ok && !completer.isCompleted) {
            completer.complete(
              ResolvedEndpoint(
                transport: candidate.transport,
                baseUri: candidate.uri,
                pinnedCertSha256: candidate.pinnedCertSha256,
                latencyMs: _now().millisecondsSinceEpoch - started == 0
                    ? 1
                    : _now().millisecondsSinceEpoch - started,
              ),
            );
            return;
          }
        } catch (_) {}
        pending--;
        if (pending == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      }();
    }
    return completer.future.timeout(timeout, onTimeout: () => null);
  }
}
