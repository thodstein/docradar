import 'tunnel_state.dart';

/// Builds the JSON printed by `docradar.exe --setup-web-tunnel` (W3).
class WebTunnelCli {
  WebTunnelCli._();

  static Map<String, dynamic> result({
    required TunnelState state,
    required String? localUrl,
    required String authPin,
    String? error,
  }) {
    final online =
        state.status == TunnelStatus.online &&
        (state.publicUrl ?? '').trim().isNotEmpty;
    return {
      'status': online ? 'online' : 'error',
      'public_url': state.publicUrl,
      'local_url': localUrl,
      'auth_pin': authPin,
      'verified_http_200': online,
      if (!online) 'error': error ?? state.message ?? 'tunnel_error',
    };
  }
}
