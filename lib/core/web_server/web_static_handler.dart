import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_static/shelf_static.dart';

/// Serves the compiled Flutter Web client (`web_client/`) with SPA fallback and
/// strict browser security headers (W2).
class WebStaticHandler {
  WebStaticHandler({required this.webClientDir}) {
    try {
      if (webClientDir.existsSync()) {
        _static = createStaticHandler(
          webClientDir.path,
          defaultDocument: 'index.html',
          serveFilesOutsidePath: false,
          listDirectories: false,
        );
      }
    } catch (_) {
      _static = null;
    }
  }

  final Directory webClientDir;
  Handler? _static;

  static const Map<String, String> securityHeaders = {
    'cache-control': 'no-store, no-cache, must-revalidate',
    'pragma': 'no-cache',
    'expires': '0',
    'content-security-policy':
        "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; "
        "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; "
        "font-src 'self' data:; connect-src 'self' blob: data:; "
        "object-src 'none'; "
        "frame-src 'self' blob:; worker-src 'self' blob:; base-uri 'self'; "
        "form-action 'self'; frame-ancestors 'none'",
    'x-frame-options': 'DENY',
    'x-content-type-options': 'nosniff',
    'referrer-policy': 'no-referrer',
    'permissions-policy': 'camera=(), microphone=(), geolocation=()',
  };

  static final Set<String> spaRoutes = {
    '/',
    '/dashboard',
    '/archive',
    '/registry',
    '/inbox',
    '/settings',
    '/trash',
    '/sync',
    '/reports',
    '/releases',
    '/web-access',
  };

  static bool _isSpaPath(String path) {
    if (spaRoutes.contains(path)) return true;
    if (path.startsWith('/api/')) return false;
    final last = path.split('/').last;
    return !last.contains('.');
  }

  Future<Response> handle(Request request) async {
    final method = request.method.toUpperCase();
    if (method != 'GET' && method != 'HEAD') {
      return _withHeaders(Response(405, body: 'method_not_allowed'));
    }
    final path = request.requestedUri.path;
    if (path == '/api' || path.startsWith('/api/')) {
      return _withHeaders(Response.notFound('not_found'));
    }
    final staticHandler = _static;
    if (staticHandler != null) {
      try {
        final response = await staticHandler(request);
        if (response.statusCode != 404) {
          return _withHeaders(response);
        }
        if (_isSpaPath(path)) {
          return _withHeaders(await _indexResponse());
        }
        return _withHeaders(response);
      } catch (_) {
        if (_isSpaPath(path)) {
          return _withHeaders(await _indexResponse());
        }
        return _withHeaders(Response.internalServerError(body: 'error'));
      }
    }
    if (_isSpaPath(path)) {
      return _withHeaders(await _indexResponse());
    }
    return _withHeaders(Response.notFound('not_found'));
  }

  Future<Response> _indexResponse() async {
    final index = File(
      '${webClientDir.path}${Platform.pathSeparator}index.html',
    );
    if (index.existsSync()) {
      final bytes = await index.readAsBytes();
      return Response.ok(
        bytes,
        headers: {
          'content-type': 'text/html; charset=utf-8',
          'content-length': '${bytes.length}',
        },
      );
    }
    return Response.ok(
      _placeholderHtml,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  }

  static Response _withHeaders(Response response) =>
      response.change(headers: securityHeaders);

  static const String _placeholderHtml = '''
<!doctype html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>DocRadar Web</title></head>
<body><h1>DocRadar Web</h1>
<p>Веб-клиент ещё не собран. Выполните <code>flutter build web --release --no-web-resources-cdn</code> и положите результат в <code>web_client/</code> рядом с приложением.</p>
</body></html>
''';
}

/// Applies the security headers to every response (static and API).
Middleware webSecurityHeadersMiddleware() {
  return (inner) => (request) async {
    final response = await inner(request);
    return response.change(headers: WebStaticHandler.securityHeaders);
  };
}
