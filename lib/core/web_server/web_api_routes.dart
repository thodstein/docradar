import 'dart:convert';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import '../webauth/web_crypto.dart';
import 'web_api_backend.dart';
import 'web_auth_middleware.dart';

/// Protected Zero-Knowledge API for the embedded Flutter Web client.
class WebApiRoutes {
  WebApiRoutes({required this.backend, required this.auth, this.version = ''});

  final WebApiBackend backend;
  final WebAuthService auth;
  final String version;

  static final RegExp _uuidPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');
  static final RegExp _docIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,80}$');

  static Response _json(Object body, {int status = 200}) => Response(
    status,
    body: jsonEncode(body),
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  );

  static const int defaultBodyLimit = 256 * 1024 * 1024;
  static const int authBodyLimit = 8 * 1024;

  static Future<Uint8List> _readBody(
    Request request, {
    int maxBytes = defaultBodyLimit,
  }) async {
    final declared = int.tryParse(request.headers['content-length'] ?? '');
    if (declared != null && declared > maxBytes) {
      throw const _BodyTooLarge();
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (builder.length + chunk.length > maxBytes) {
        throw const _BodyTooLarge();
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  static String _clientIp(Request request) =>
      (request.context['web_client_ip'] ?? '127.0.0.1').toString();

  static String _userAgent(Request request) =>
      (request.headers['user-agent'] ?? '').trim();

  Future<Response> handle(Request request) async {
    try {
      final method = request.method.toUpperCase();
      final path = request.requestedUri.path;
      final query = request.requestedUri.queryParameters;

      if (method == 'GET' && path == '/api/v1/health') {
        return _json({
          'status': backend.isReady ? 'ok' : 'locked',
          'service': 'docradar-web',
          'version': version,
          'vault_ready': backend.isReady,
          'server_time': DateTime.now().millisecondsSinceEpoch,
        });
      }
      if (method == 'POST' && path == '/api/v1/auth/prepare') {
        return await _prepare(
          await _readBody(request, maxBytes: authBodyLimit),
          request,
        );
      }
      if (method == 'POST' && path == '/api/v1/auth/login') {
        return await _login(
          await _readBody(request, maxBytes: authBodyLimit),
          request,
        );
      }
      if (method == 'POST' && path == '/api/v1/auth/logout') {
        return await _logout(
          request,
          await _readBody(request, maxBytes: authBodyLimit),
        );
      }

      if (!backend.isReady) {
        return _json({'error': 'vault_locked'}, status: 503);
      }
      final dek = backend.dek;
      final webKey = WebCrypto.webApiKeyFromDek(dek);

      if (method == 'GET' &&
          (path == '/api/v1/vault' || path == '/api/v1/vault/bootstrap')) {
        final data = await backend.bootstrap();
        return _json({'enc': await WebCrypto.encryptJson(webKey, data)});
      }
      if (method == 'GET' && path == '/api/v1/releases') {
        final refresh = query['refresh'] == '1' || query['refresh'] == 'true';
        final data = await backend.releases(refresh: refresh);
        return _json({'enc': await WebCrypto.encryptJson(webKey, data)});
      }
      if (method == 'GET' && path == '/api/v1/search') {
        final q = (query['q'] ?? '').trim();
        final items = q.isEmpty
            ? const <Map<String, dynamic>>[]
            : await backend.search(q);
        return _json({
          'enc': await WebCrypto.encryptJson(webKey, {'items': items}),
        });
      }
      if (method == 'GET' && path.startsWith('/api/v1/documents/')) {
        final id = path.substring('/api/v1/documents/'.length);
        if (!_docIdPattern.hasMatch(id)) {
          return _json({'error': 'bad_document_id'}, status: 400);
        }
        final detail = await backend.documentDetail(id);
        if (detail == null) {
          return _json({'error': 'not_found'}, status: 404);
        }
        return _json({'enc': await WebCrypto.encryptJson(webKey, detail)});
      }
      if (method == 'GET' && path.startsWith('/api/v1/blobs/')) {
        final rest = path.substring('/api/v1/blobs/'.length);
        final parts = rest.split('/');
        final uuid = parts.first;
        if (!_uuidPattern.hasMatch(uuid)) {
          return _json({'error': 'bad_blob_uuid'}, status: 400);
        }
        if (parts.length == 1) {
          final bytes = await backend.encryptedBlob(uuid);
          if (bytes == null) {
            return _json({'error': 'blob_not_found'}, status: 404);
          }
          return Response.ok(
            bytes,
            headers: {
              'content-type': 'application/octet-stream',
              'content-length': '${bytes.length}',
              'cache-control': 'no-store',
            },
          );
        }
        if (parts.length == 3 && parts[1] == 'page') {
          final page = int.tryParse(parts[2]);
          if (page == null || page < 0) {
            return _json({'error': 'bad_page'}, status: 400);
          }
          final dpi = (int.tryParse(query['dpi'] ?? '') ?? 120).clamp(72, 200);
          final format = (query['format'] ?? 'webp').toLowerCase();
          final preview = await backend.pagePreview(
            uuid,
            page,
            dpi: dpi,
            format: format == 'jpeg' || format == 'jpg' ? 'jpeg' : 'webp',
          );
          if (preview == null) {
            return _json({'error': 'page_not_available'}, status: 404);
          }
          final encrypted = await WebCrypto.encryptBytes(webKey, preview.bytes);
          return Response.ok(
            encrypted,
            headers: {
              'content-type': 'application/octet-stream',
              'x-docradar-mime': preview.mimeType,
              'content-length': '${encrypted.length}',
              'cache-control': 'no-store',
            },
          );
        }
        return _json({'error': 'not_found'}, status: 404);
      }
      if (method == 'GET' && path == '/api/v1/export') {
        final ids = (query['ids'] ?? '')
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty && _docIdPattern.hasMatch(e))
            .toList();
        if (ids.isEmpty) {
          return _json({'error': 'no_documents'}, status: 400);
        }
        final format = (query['format'] ?? 'zip').toLowerCase();
        if (format != 'zip' && format != 'pdf') {
          return _json({'error': 'bad_format'}, status: 400);
        }
        final file = await backend.exportBundle(
          documentIds: ids,
          format: format,
        );
        if (file == null) {
          return _json({'error': 'export_failed'}, status: 404);
        }
        final encrypted = await WebCrypto.encryptBytes(webKey, file.bytes);
        return Response.ok(
          encrypted,
          headers: {
            'content-type': 'application/octet-stream',
            'x-docradar-format': format,
            'x-docradar-mime': file.mimeType,
            'content-length': '${encrypted.length}',
            'cache-control': 'no-store',
          },
        );
      }
      if (method == 'POST' && path == '/api/v1/upload') {
        final raw = utf8
            .decode(
              await _readBody(request, maxBytes: defaultBodyLimit),
              allowMalformed: false,
            )
            .trim();
        if (raw.isEmpty) return _json({'error': 'empty_body'}, status: 400);
        Map<String, dynamic> body;
        try {
          final decoded = await WebCrypto.decryptJson(webKey, raw);
          body = (decoded as Map).cast<String, dynamic>();
        } catch (_) {
          return _json({'error': 'bad_envelope'}, status: 400);
        }
        final blobUuid = (body['blob_uuid'] ?? '').toString();
        if (!_uuidPattern.hasMatch(blobUuid)) {
          return _json({'error': 'bad_blob_uuid'}, status: 400);
        }
        final filename = (body['filename'] ?? '').toString().trim();
        if (filename.isEmpty || filename.length > 255) {
          return _json({'error': 'bad_filename'}, status: 400);
        }
        if (RegExp(r'[\\/:*?"<>|\x00-\x1f]').hasMatch(filename) ||
            filename == '.' ||
            filename == '..') {
          return _json({'error': 'bad_filename'}, status: 400);
        }
        Uint8List encryptedBlob;
        try {
          encryptedBlob = base64Decode((body['data_b64'] ?? '').toString());
        } catch (_) {
          return _json({'error': 'bad_upload_data'}, status: 400);
        }
        if (encryptedBlob.length < 16) {
          return _json({'error': 'bad_blob_format'}, status: 400);
        }
        final uploaded = await backend.importEncrypted(
          WebUploadRequest(
            blobUuid: blobUuid,
            filename: filename,
            mimeType: (body['mime_type'] ?? 'application/octet-stream')
                .toString(),
            encryptedBlob: encryptedBlob,
            nonceB64: (body['nonce_b64'] ?? '').toString(),
            sha256: (body['sha256'] ?? '').toString(),
            sizeBytes:
                (body['size_bytes'] as num?)?.toInt() ?? encryptedBlob.length,
            plainBytes: (body['plain_bytes'] as num?)?.toInt() ?? 0,
            folderId: (body['folder_id'] as String?)?.trim().isEmpty == true
                ? null
                : (body['folder_id'] as String?)?.trim(),
          ),
        );
        return _json({
          'enc': await WebCrypto.encryptJson(webKey, {'ok': true, ...uploaded}),
        });
      }
      if (method == 'POST' && path == '/api/v1/folders') {
        final raw = await _readBody(request, maxBytes: authBodyLimit);
        final wrapper = (jsonDecode(utf8.decode(raw)) as Map?)?.cast<String, dynamic>();
        final enc = (wrapper?['enc'] ?? '').toString();
        final body = enc.isNotEmpty
            ? ((await WebCrypto.decryptJson(webKey, enc)) as Map)
                  .cast<String, dynamic>()
            : (wrapper ?? const <String, dynamic>{});
        final name = (body['name'] ?? '').toString().trim();
        if (name.isEmpty) {
          return _json({'error': 'empty_folder_name'}, status: 400);
        }
        final parentId = (body['parent_id'] ?? '').toString().trim();
        final created = await backend.createFolder(
          name: name,
          parentId: parentId.isEmpty ? null : parentId,
        );
        return _json({'enc': await WebCrypto.encryptJson(webKey, created)});
      }
      if (method == 'POST' && path == '/api/v1/documents') {
        final raw = await _readBody(request, maxBytes: authBodyLimit);
        final wrapper = (jsonDecode(utf8.decode(raw)) as Map?)?.cast<String, dynamic>();
        final enc = (wrapper?['enc'] ?? '').toString();
        final body = enc.isNotEmpty
            ? ((await WebCrypto.decryptJson(webKey, enc)) as Map)
                  .cast<String, dynamic>()
            : (wrapper ?? const <String, dynamic>{});
        final title = (body['title'] ?? '').toString().trim();
        if (title.isEmpty) {
          return _json({'error': 'empty_title'}, status: 400);
        }
        final saved = await backend.upsertDocument(
          id: (body['id'] ?? '').toString().trim().isEmpty
              ? null
              : body['id'].toString().trim(),
          title: title,
          docType: body['doc_type']?.toString(),
          docNumber: body['doc_number']?.toString(),
          issuer: body['issuer']?.toString(),
          notes: body['notes']?.toString(),
          folderId: body['folder_id']?.toString(),
          dueDateMs: (body['due_date_ms'] as num?)?.toInt(),
        );
        return _json({'enc': await WebCrypto.encryptJson(webKey, saved)});
      }
      if (method == 'POST' &&
          path.startsWith('/api/v1/documents/') &&
          path.endsWith('/move')) {
        final id = path.substring(
          '/api/v1/documents/'.length,
          path.length - '/move'.length,
        );
        if (!_docIdPattern.hasMatch(id)) {
          return _json({'error': 'bad_document_id'}, status: 400);
        }
        final raw = await _readBody(request, maxBytes: authBodyLimit);
        final wrapper = (jsonDecode(utf8.decode(raw)) as Map?)?.cast<String, dynamic>();
        final enc = (wrapper?['enc'] ?? '').toString();
        final body = enc.isNotEmpty
            ? ((await WebCrypto.decryptJson(webKey, enc)) as Map)
                  .cast<String, dynamic>()
            : (wrapper ?? const <String, dynamic>{});
        final rawFolder = (body['folder_id'] ?? '').toString().trim();
        final isArchived = body['is_archived'] is bool
            ? body['is_archived'] as bool
            : null;
        final moved = await backend.moveDocument(
          documentId: id,
          folderId: rawFolder.isEmpty ? null : rawFolder,
          isArchived: isArchived,
        );
        return _json({'enc': await WebCrypto.encryptJson(webKey, moved)});
      }
      return _json({'error': 'not_found'}, status: 404);
    } on _BodyTooLarge {
      return _json({'error': 'payload_too_large'}, status: 413);
    } on FormatException catch (e) {
      return _json({'error': 'bad_format', 'message': e.message}, status: 400);
    } catch (_) {
      return _json({'error': 'internal_error'}, status: 500);
    }
  }

  Future<Response> _prepare(Uint8List body, Request request) async {
    Map<String, dynamic> payload;
    try {
      payload = (jsonDecode(utf8.decode(body)) as Map).cast<String, dynamic>();
    } catch (_) {
      return _json({'error': 'bad_request'}, status: 400);
    }
    final pin = (payload['pin'] ?? '').toString();
    final checked = await auth.verifyPin(pin, clientIp: _clientIp(request));
    if (!checked.ok) {
      return _json({'error': checked.error}, status: checked.status);
    }
    if (!backend.isReady) {
      return _json({'error': 'vault_locked'}, status: 503);
    }
    return _json(backend.vaultMeta());
  }

  Future<Response> _login(Uint8List body, Request request) async {
    Map<String, dynamic> payload;
    try {
      payload = (jsonDecode(utf8.decode(body)) as Map).cast<String, dynamic>();
    } catch (_) {
      return _json({'error': 'bad_request'}, status: 400);
    }
    final pin = (payload['pin'] ?? '').toString();
    final ip = _clientIp(request);
    final checked = await auth.verifyPin(pin, clientIp: ip);
    if (!checked.ok) {
      return _json({'error': checked.error}, status: checked.status);
    }
    if (!backend.isReady) {
      return _json({'error': 'vault_locked'}, status: 503);
    }
    final session = await auth.createSession(
      clientIp: ip,
      userAgent: _userAgent(request),
    );
    return _json({
      'token': session.id,
      'created_at': session.createdAt,
      'expires_hint_minutes': 24 * 60,
    });
  }

  Future<Response> _logout(Request request, Uint8List body) async {
    String? token = WebAuthMiddleware.bearerOf(request);
    if (token == null && body.isNotEmpty) {
      try {
        final map = (jsonDecode(utf8.decode(body)) as Map)
            .cast<String, dynamic>();
        token = (map['token'] ?? '').toString();
      } catch (_) {}
    }
    await auth.logout(token);
    return _json({'ok': true});
  }
}

class _BodyTooLarge implements Exception {
  const _BodyTooLarge();
}
