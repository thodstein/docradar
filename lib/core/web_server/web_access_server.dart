import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../utils/safe_log.dart';
import 'web_api_backend.dart';
import 'web_api_routes.dart';
import 'web_auth_middleware.dart';
import 'web_static_handler.dart';

class WebAccessException implements Exception {
  const WebAccessException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Embedded HTTP server on the home PC capable of serving the Flutter Web
/// client and the Zero-Knowledge `/api/v1` API. It binds to loopback only;
/// external access is published by [TunnelManager].
class WebAccessServer {
  WebAccessServer({
    required this.webClientDir,
    required this.auth,
    required this.backend,
    this.port = 47821,
    InternetAddress? address,
    this.version = '',
  }) : address = address ?? InternetAddress.loopbackIPv4,
       routes = WebApiRoutes(backend: backend, auth: auth, version: version);

  final Directory webClientDir;
  final WebAuthService auth;
  final WebApiBackend backend;
  final int port;
  final InternetAddress address;
  final String version;
  final WebApiRoutes routes;

  late final WebStaticHandler _static = WebStaticHandler(
    webClientDir: webClientDir,
  );
  HttpServer? _server;

  bool get isRunning => _server != null;
  int get actualPort => _server?.port ?? port;
  String get localUrl => 'http://127.0.0.1:$actualPort';

  /// Builds the full request pipeline; exposed for unit tests without sockets.
  Handler buildHandler() {
    final apiPipeline = const Pipeline()
        .addMiddleware(WebAuthMiddleware(auth).call())
        .addHandler(routes.handle);
    return const Pipeline()
        .addMiddleware(webSecurityHeadersMiddleware())
        .addHandler((request) {
          final path = request.requestedUri.path;
          if (path == '/api' || path.startsWith('/api/')) {
            return apiPipeline(request);
          }
          return _static.handle(request);
        });
  }

  Future<void> start() async {
    if (_server != null) return;
    try {
      _server = await shelf_io.serve(buildHandler(), address, port);
      SafeLog.info(
        'Web access server started on port ${_server!.port}',
        name: 'web',
      );
    } on SocketException {
      throw WebAccessException(
        'Порт $port уже занят. Укажите другой порт веб-доступа в настройках.',
      );
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
    SafeLog.info('Web access server stopped', name: 'web');
  }
}
