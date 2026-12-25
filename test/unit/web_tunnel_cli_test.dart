import 'package:docradar/core/platform/app_paths_resolver.dart';
import 'package:docradar/core/tunnel/tunnel_manager.dart';
import 'package:docradar/core/tunnel/tunnel_state.dart';
import 'package:docradar/core/tunnel/web_tunnel_cli.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('W3 WebTunnelCli JSON contract', () {
    test('online result exposes public/local URL, PIN and verified flag', () {
      final state = TunnelState(
        status: TunnelStatus.online,
        mode: TunnelMode.quick,
        publicUrl: 'https://demo.trycloudflare.com',
        localUrl: 'http://127.0.0.1:47821',
      );
      final json = WebTunnelCli.result(
        state: state,
        localUrl: 'http://127.0.0.1:47821',
        authPin: '849201',
      );
      expect(json['status'], 'online');
      expect(json['public_url'], 'https://demo.trycloudflare.com');
      expect(json['local_url'], 'http://127.0.0.1:47821');
      expect(json['auth_pin'], '849201');
      expect(json['verified_http_200'], isTrue);
      expect(json.containsKey('error'), isFalse);
    });

    test('offline/error result is not verified and carries an error code', () {
      final json = WebTunnelCli.result(
        state: TunnelState(
          status: TunnelStatus.error,
          mode: TunnelMode.named,
          message: 'health_check_failed',
        ),
        localUrl: null,
        authPin: '123456',
        error: 'health_check_failed',
      );
      expect(json['status'], 'error');
      expect(json['verified_http_200'], isFalse);
      expect(json['error'], 'health_check_failed');
      expect(
        WebTunnelCli.result(
          state: const TunnelState(status: TunnelStatus.offline),
          localUrl: null,
          authPin: '1',
        )['verified_http_200'],
        isFalse,
      );
    });
  });

  test('TunnelException has readable toString', () {
    expect(
      TunnelException('checksum_mismatch').toString(),
      contains('checksum_mismatch'),
    );
  });

  test('CliArgs parses --portable, --setup-web-tunnel, --mode and --quickstart', () {
    final cli = CliArgs.parse([
      '--portable',
      '--setup-web-tunnel',
      '--mode=quick',
      '--quickstart',
    ]);
    expect(cli.has('portable'), isTrue);
    expect(cli.has('setup-web-tunnel'), isTrue);
    expect(cli.has('quickstart'), isTrue);
    expect(cli['mode'], 'quick');
  });
}
