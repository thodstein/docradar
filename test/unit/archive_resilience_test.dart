import 'dart:async';

import 'package:docradar/app/settings.dart';
import 'package:docradar/core/archive/on_demand/endpoint_resolver.dart';
import 'package:docradar/core/archive/on_demand/pc_status_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

class _ThrowingResolver extends EndpointResolver {
  _ThrowingResolver()
    : super(
        lanCandidates: const [],
        vpnCandidates: const [],
        mirrorCandidates: const [],
        probe: (_, _) async => false,
      );

  @override
  Future<ResolvedEndpoint> resolvePrimaryVault({
    Duration lanTimeout = const Duration(milliseconds: 800),
    Duration vpnTimeout = const Duration(milliseconds: 1200),
  }) async {
    throw StateError('endpoint resolver exploded');
  }
}

EndpointResolver _vpnResolver(Uri vpnUri, String pin) => EndpointResolver(
  lanCandidates: const [],
  vpnCandidates: [
    EndpointCandidate(
      uri: vpnUri,
      transport: EndpointTransport.vpn,
      pinnedCertSha256: pin,
    ),
  ],
  mirrorCandidates: const [],
  probe: (uri, _) async => uri == vpnUri,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PcStatusMonitor resilience', () {
    test('throwing resolver does not leak errors from checkNow/start and recovers', () async {
      final vpnUri = Uri.parse('https://100.64.0.15:47821');
      const pin = 'bb';
      var healthy = false;
      final changes = <ResolvedEndpoint>[];
      final monitor = PcStatusMonitor(
        resolverProvider: () async =>
            healthy ? _vpnResolver(vpnUri, pin) : _ThrowingResolver(),
        interval: const Duration(milliseconds: 5),
        onChanged: changes.add,
      );
      addTearDown(monitor.dispose);

      // checkNow() swallows resolver failures and stays offline.
      final failedCheck = await monitor.checkNow();
      expect(failedCheck.transport, EndpointTransport.offline);
      expect(monitor.endpoint.transport, EndpointTransport.offline);
      expect(monitor.labelRu, 'ПК офлайн');
      expect(changes, isEmpty);

      // start() must not surface an unhandled error from its background probe.
      final uncaught = <Object>[];
      await runZonedGuarded<Future<void>>(() async {
        monitor.start();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        monitor.stop();
        while (monitor.isChecking) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }, (error, _) => uncaught.add(error));
      expect(uncaught, isEmpty);
      expect(monitor.endpoint.transport, EndpointTransport.offline);
      expect(changes, isEmpty);

      // After recovery the next check reports the VPN endpoint.
      healthy = true;
      final recovered = await monitor.checkNow();
      expect(recovered.transport, EndpointTransport.vpn);
      expect(recovered.baseUri, vpnUri);
      expect(recovered.pinnedCertSha256, pin);
      expect(monitor.endpoint.transport, EndpointTransport.vpn);
      expect(monitor.endpoint.baseUri, vpnUri);
      expect(monitor.labelRu, 'ПК в сети (VPN)');
      expect(changes, hasLength(1));
      expect(changes.single.transport, EndpointTransport.vpn);
    });

    test('online endpoint degrades to offline when resolver throws', () async {
      final vpnUri = Uri.parse('https://100.64.0.15:47821');
      var fail = false;
      final changes = <EndpointTransport>[];
      final monitor = PcStatusMonitor(
        resolverProvider: () async =>
            fail ? _ThrowingResolver() : _vpnResolver(vpnUri, 'ee'),
        onChanged: (e) => changes.add(e.transport),
      );
      addTearDown(monitor.dispose);
      final online = await monitor.checkNow();
      expect(online.transport, EndpointTransport.vpn);
      fail = true;
      final degraded = await monitor.checkNow();
      expect(degraded.transport, EndpointTransport.offline);
      expect(monitor.endpoint.transport, EndpointTransport.offline);
      expect(monitor.labelRu, 'ПК офлайн');
      expect(changes, [EndpointTransport.vpn, EndpointTransport.offline]);
    });

    test(
      'dispose suppresses onChanged and checkNow returns current endpoint',
      () async {
        final vpnUri = Uri.parse('https://100.64.0.15:47821');
        final changes = <EndpointTransport>[];
        final monitor = PcStatusMonitor(
          resolver: _vpnResolver(vpnUri, 'cc'),
          interval: const Duration(milliseconds: 5),
          onChanged: (e) => changes.add(e.transport),
        );
        addTearDown(monitor.dispose);

        final online = await monitor.checkNow();
        expect(online.transport, EndpointTransport.vpn);
        expect(changes, [EndpointTransport.vpn]);

        monitor.dispose();
        final afterDispose = await monitor.checkNow();
        expect(afterDispose.transport, EndpointTransport.vpn);
        expect(afterDispose.baseUri, vpnUri);

        monitor.start();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(monitor.endpoint.transport, EndpointTransport.vpn);
        expect(changes, [EndpointTransport.vpn]);

        // A monitor disposed before any probe never invokes onChanged.
        final untouchedChanges = <EndpointTransport>[];
        final untouched = PcStatusMonitor(
          resolver: _vpnResolver(vpnUri, 'dd'),
          onChanged: (e) => untouchedChanges.add(e.transport),
        );
        untouched.dispose();
        final offline = await untouched.checkNow();
        expect(offline.transport, EndpointTransport.offline);
        expect(untouched.endpoint.transport, EndpointTransport.offline);
        expect(untouchedChanges, isEmpty);
      },
    );
  });

  group('Archive settings', () {
    test('archiveAutoPinHot round-trips through settings JSON', () {
      final s = AppSettings()..archiveAutoPinHot = true;
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.archiveAutoPinHot, isTrue);
      final off = AppSettings.fromJson(const {});
      expect(off.archiveAutoPinHot, isFalse);
    });
  });
}
