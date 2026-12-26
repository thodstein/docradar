import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/web_vault_backend.dart';
import 'package:docradar/core/app_version.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/crypto/vault_manager.dart';
import 'package:docradar/core/crypto/drb1.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/webauth/web_crypto.dart';
import 'package:docradar/core/web_server/web_access_server.dart';
import 'package:docradar/core/web_server/web_api_backend.dart';
import 'package:docradar/core/web_server/web_auth_middleware.dart';
import 'package:docradar/core/web_server/web_static_handler.dart';
import 'package:docradar/web/web_api_client.dart';
import '../support/repo_harness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart' as shelf;

class _FakeBackend implements WebApiBackend {
  _FakeBackend(this.dek);
  @override
  final Uint8List dek;
  bool ready = true;
  WebUploadRequest? lastUpload;
  @override
  bool get isReady => ready;

  @override
  Map<String, dynamic> vaultMeta() => {
    'vault_id': 'vault-1',
    'salt_b64': base64Encode(List<int>.filled(16, 1)),
    'kdf': const {
      'algorithm': 'argon2id',
      'memory_kb': 256,
      'iterations': 1,
      'parallelism': 1,
    },
    'wrapped_dek': const {
      'nonce_b64': 'AA==',
      'cipher_b64': 'AA==',
      'mac_b64': 'AA==',
    },
    'vault_kcv': WebCrypto.computeKcv(dek),
    'device_name': 'Test PC',
    'idle_timeout_minutes': 10,
  };

  @override
  Future<Map<String, dynamic>> bootstrap() async => {
    'documents': [
      {'id': 'd1', 'title': 'Документ 1'},
    ],
    'stats': {'total': 1},
  };

  @override
  Future<List<Map<String, dynamic>>> search(String query) async => [
    {'id': 'd1', 'title': 'Документ 1', 'query': query},
  ];

  @override
  Future<Map<String, dynamic>?> documentDetail(String id) async => id == 'd1'
      ? {'id': 'd1', 'title': 'Документ 1', 'ocr_text': 'OCR'}
      : null;

  @override
  Future<Uint8List?> encryptedBlob(String blobUuid) async =>
      Uint8List.fromList([0x44, 0x52, 0x42, 0x31, 1, 2, 3]);

  @override
  Future<WebPagePreview?> pagePreview(
    String blobUuid,
    int pageIndex, {
    int dpi = 120,
    String format = 'webp',
  }) async => WebPagePreview(
    bytes: Uint8List.fromList([9, 8, 7, pageIndex]),
    mimeType: 'image/webp',
  );

  @override
  Future<Map<String, dynamic>> importEncrypted(WebUploadRequest upload) async {
    lastUpload = upload;
    return {'document_id': 'd-new', 'attachment_id': 'a-new'};
  }

  @override
  Future<WebExportFile?> exportBundle({
    required List<String> documentIds,
    required String format,
    String? password,
  }) async => WebExportFile(
    bytes: Uint8List.fromList(
      utf8.encode('ZIPDATA:$format:${documentIds.join(',')}'),
    ),
    filename: 'package.$format',
    mimeType: format == 'pdf' ? 'application/pdf' : 'application/zip',
  );

  @override
  Future<Map<String, dynamic>> createFolder({
    required String name,
    String? parentId,
  }) async => {
    'id': 'f-new',
    'name': name,
    'parent_id': parentId,
    'workspace_id': 'ws-1',
  };

  @override
  Future<Map<String, dynamic>> moveDocument({
    required String documentId,
    String? folderId,
    bool? isArchived,
  }) async => {
    'ok': true,
    'document_id': documentId,
    'folder_id': folderId,
    if (isArchived != null) 'is_archived': isArchived,
  };

  @override
  Future<Map<String, dynamic>> upsertDocument({
    String? id,
    required String title,
    String? docType,
    String? docNumber,
    String? issuer,
    String? notes,
    String? folderId,
    int? dueDateMs,
  }) async => {
    'id': id ?? 'new-doc-1',
    'title': title,
    'doc_type': docType ?? 'standard',
    'doc_number': docNumber ?? '',
    'issuer': issuer ?? '',
    'notes': notes ?? '',
    'folder_id': folderId,
    'due_date_ms': dueDateMs,
  };

  @override
  Future<Map<String, dynamic>> releases({bool refresh = false}) async => {
    'current_version': '1.4.5',
    'current_build': 11,
    'repo': 'thodstein/docradar',
    'from_cache': !refresh,
    'update_available': false,
    'releases': [
      {
        'tag_name': 'auto-build-1.4.5-b11-20261224-062031-30944a4',
        'name': 'DocRadar 1.4.5 build 11',
        'prerelease': true,
        'published_at': 1766557256000,
        'html_url': 'https://github.com/thodstein/docradar/releases/tag/auto-build-1.4.5-b11-20261224-062031-30944a4',
        'body': 'Test release',
        'is_latest_manifest': true,
        'assets': [
          {
            'name': 'docradar_update.json',
            'size': 321,
            'download_url': 'https://github.com/thodstein/docradar/releases/download/auto-latest/docradar_update.json',
            'is_manifest': true,
            'is_update_package': false,
          },
        ],
      },
    ],
  };
}

Future<({int status, Map<String, String> headers, List<int> body})> _http(
  String method,
  String url, {
  Map<String, String> headers = const {},
  List<int>? body,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, Uri.parse(url));
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentLength = body.length;
      req.add(body);
    }
    final resp = await req.close();
    final bytes = <int>[];
    await for (final chunk in resp) {
      bytes.addAll(chunk);
    }
    final h = <String, String>{};
    resp.headers.forEach(
      (name, values) => h[name.toLowerCase()] = values.join(','),
    );
    return (status: resp.statusCode, headers: h, body: bytes);
  } finally {
    client.close(force: true);
  }
}

void main() {
  final crypto = DefaultCryptoService();

  group('W2 WebCrypto and DRB1', () {
    test('Argon2id unwrap, KCV and envelope encryption round-trip', () async {
      final dek = Uint8List.fromList(List<int>.generate(32, (i) => i * 3 + 1));
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
      const kdf = {
        'algorithm': 'argon2id',
        'memory_kb': 256,
        'iterations': 1,
        'parallelism': 1,
      };
      final kek = await WebCrypto.deriveKek(
        password: 'Master#Pass123',
        salt: salt,
        memoryKb: 256,
        iterations: 1,
        parallelism: 1,
      );
      final wrapped = await crypto.wrapKey(dek, kek);
      final unwrapped = await WebCrypto.unwrapDek(
        password: 'Master#Pass123',
        salt: salt,
        kdf: kdf,
        wrappedDek: wrapped.toJson(),
      );
      expect(unwrapped, dek);
      expect(WebCrypto.computeKcv(dek), crypto.computeKcv(dek));
      expect(
        () => WebCrypto.unwrapDek(
          password: 'Wrong#Pass123',
          salt: salt,
          kdf: kdf,
          wrappedDek: wrapped.toJson(),
        ),
        throwsA(anything),
      );
      final webKey = WebCrypto.webApiKeyFromDek(dek);
      final enc = await WebCrypto.encryptJson(webKey, {'secret': 'данные'});
      expect(await WebCrypto.decryptJson(webKey, enc), {'secret': 'данные'});
      final bytes = await WebCrypto.encryptBytes(
        webKey,
        Uint8List.fromList([1, 2, 3, 4]),
      );
      expect(await WebCrypto.decryptBytes(webKey, bytes), [1, 2, 3, 4]);
      final tampered = Uint8List.fromList(bytes)..[bytes.length - 1] ^= 0xFF;
      expect(() => WebCrypto.decryptBytes(webKey, tampered), throwsA(anything));
    });

    test(
      'DRB1 browser cipher is compatible with DefaultCryptoService',
      () async {
        final key = Uint8List.fromList(List<int>.generate(32, (i) => 200 - i));
        final plain = Uint8List.fromList(
          List<int>.generate(5000, (i) => (i * 7) % 256),
        );
        final uuid = '11111111-2222-3333-4444-555555555555';
        final enc = await Drb1ChunkCipher.encrypt(
          plain,
          key,
          uuid,
          chunkSize: 1024,
        );
        expect(Drb1ChunkCipher.looksLikeDrb1(enc.bytes), isTrue);
        expect(await Drb1ChunkCipher.decrypt(enc.bytes, key, uuid), plain);
        // Decrypt with the server implementation.
        final serverClear = <int>[];
        await for (final chunk in crypto.decryptStream(
          Stream.value(enc.bytes),
          key,
          uuid,
        )) {
          serverClear.addAll(chunk);
        }
        expect(serverClear, plain);
        // Server-encrypted stream decrypts in the browser cipher.
        final tmp = File(
          p.join(
            Directory.systemTemp.createTempSync('docradar_drb1_').path,
            'x.enc',
          ),
        );
        addTearDown(() {
          try {
            if (tmp.parent.existsSync()) tmp.parent.deleteSync(recursive: true);
          } catch (_) {}
        });
        final sink = tmp.openWrite();
        await crypto.encryptStream(Stream.value(plain), sink, key, uuid);
        await sink.close();
        expect(
          await Drb1ChunkCipher.decrypt(tmp.readAsBytesSync(), key, uuid),
          plain,
        );
        final tampered = Uint8List.fromList(enc.bytes)..[30] ^= 0xFF;
        expect(
          () => Drb1ChunkCipher.decrypt(tampered, key, uuid),
          throwsA(anything),
        );
      },
    );

    test('WebApiClient.unlockDek verifies KCV locally', () async {
      final dek = Uint8List.fromList(List<int>.generate(32, (i) => i + 5));
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 2));
      final kek = await WebCrypto.deriveKek(
        password: 'Master#Pass123',
        salt: salt,
        memoryKb: 256,
        iterations: 1,
        parallelism: 1,
      );
      final wrapped = await crypto.wrapKey(dek, kek);
      final meta = WebVaultMeta(
        vaultId: 'v',
        saltB64: base64Encode(salt),
        kdf: const {
          'algorithm': 'argon2id',
          'memory_kb': 256,
          'iterations': 1,
          'parallelism': 1,
        },
        wrappedDek: wrapped.toJson(),
        vaultKcv: WebCrypto.computeKcv(dek),
        deviceName: 'PC',
        idleTimeoutMinutes: 10,
      );
      expect(
        await WebApiClient.unlockDek(
          masterPassword: 'Master#Pass123',
          meta: meta,
        ),
        dek,
      );
      expect(
        () => WebApiClient.unlockDek(masterPassword: 'bad', meta: meta),
        throwsA(isA<WebApiException>()),
      );
    });
  });

  group('W2 WebStaticHandler', () {
    test('serves SPA fallback with strict security headers', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_web_static_');
      addTearDown(() {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      File(p.join(dir.path, 'index.html'))
          .writeAsStringSync('<html>DocRadar Web</html>');
      File(p.join(dir.path, 'app.js')).writeAsStringSync('console.log(1);');
      final handler = WebStaticHandler(webClientDir: dir);
      final root = await handler.handle(
        shelf.Request('GET', Uri.parse('http://localhost/')),
      );
      expect(root.statusCode, 200);
      expect(await root.readAsString(), contains('DocRadar Web'));
      expect(root.headers['cache-control'], contains('no-store'));
      expect(root.headers['x-frame-options'], 'DENY');
      expect(root.headers['x-content-type-options'], 'nosniff');
      expect(
        root.headers['content-security-policy'],
        contains("default-src 'self'"),
      );
      final csp = root.headers['content-security-policy']!;
      final scriptSrc = RegExp(r'script-src ([^;]+)')
          .firstMatch(csp)!
          .group(1)!;
      expect(scriptSrc, contains("'self'"));
      expect(scriptSrc, isNot(contains("'unsafe-inline'")));
      expect(csp, contains("connect-src 'self' blob: data:"));
      final spa = await handler.handle(
        shelf.Request('GET', Uri.parse('http://localhost/dashboard')),
      );
      expect(spa.statusCode, 200);
      expect(await spa.readAsString(), contains('DocRadar Web'));
      final asset = await handler.handle(
        shelf.Request('GET', Uri.parse('http://localhost/app.js')),
      );
      expect(asset.statusCode, 200);
      expect(await asset.readAsString(), contains('console.log'));
      final post = await handler.handle(
        shelf.Request('POST', Uri.parse('http://localhost/')),
      );
      expect(post.statusCode, 405);
      final api = await handler.handle(
        shelf.Request('GET', Uri.parse('http://localhost/api/v1/health')),
      );
      expect(api.statusCode, 404);
    });
  });

  group('W2 WebAuthService', () {
    test(
      'rate-limits PIN after 5 failures and unlocks after lockout',
      () async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        var now = DateTime(2026, 12, 24, 12);
        final auth = WebAuthService(
          db: db,
          pinProvider: () => '123456',
          now: () => now,
          lockoutDuration: const Duration(minutes: 5),
        );
        for (var i = 0; i < 4; i++) {
          final r = await auth.verifyPin('000000', clientIp: '1.2.3.4');
          expect(r.status, 401);
        }
        final fifth = await auth.verifyPin('000000', clientIp: '1.2.3.4');
        expect(fifth.status, 429);
        final locked = await auth.verifyPin('123456', clientIp: '1.2.3.4');
        expect(locked.status, 429);
        // Global lockout cannot be bypassed by rotating the client IP or by
        // spoofing X-Forwarded-For.
        expect(
          (await auth.verifyPin('123456', clientIp: '5.6.7.8')).status,
          429,
        );
        final spoofed = shelf.Request(
          'POST',
          Uri.parse('http://localhost/api/v1/auth/login'),
          headers: {'x-forwarded-for': '8.8.8.8', 'x-real-ip': '9.9.9.9'},
        );
        expect(WebAuthMiddleware.clientIpOf(spoofed), '127.0.0.1');
        now = now.add(const Duration(minutes: 6));
        expect(
          (await auth.verifyPin('123456', clientIp: '1.2.3.4')).ok,
          isTrue,
        );
        expect(
          (await auth.verifyPin('123456', clientIp: '5.6.7.8')).ok,
          isTrue,
        );
        expect(WebAuthService.generatePin().length, 6);
      },
    );

    test(
      'revokes sessions after server-side idle timeout and max age',
      () async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        var now = DateTime(2026, 12, 24, 12);
        final auth = WebAuthService(
          db: db,
          pinProvider: () => '123456',
          now: () => now,
          idleTimeoutMinutes: () => 10,
        );
        final s = await auth.createSession(
          clientIp: '1.2.3.4',
          userAgent: 'UA',
        );
        expect(await auth.authenticate(s.id), isNotNull);
        now = now.add(const Duration(minutes: 11));
        expect(await auth.authenticate(s.id), isNull);
        final row = (await auth.recentSessions()).firstWhere(
          (e) => e.id == s.id,
        );
        expect(row.isRevoked, 1);
        // Absolute session age limit (24h) even with recent activity.
        final fresh = await auth.createSession(
          clientIp: '1.2.3.4',
          userAgent: 'UA',
        );
        now = now.add(const Duration(hours: 25));
        expect(await auth.authenticate(fresh.id), isNull);
      },
    );
  });

  group('W2 WebAccessServer API', () {
    test(
      'health, zero-knowledge auth, encrypted API, upload/export and revoke',
      () async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        final webDir = Directory.systemTemp.createTempSync('docradar_web_srv_');
        addTearDown(() {
          try {
            if (webDir.existsSync()) webDir.deleteSync(recursive: true);
          } catch (_) {}
        });
        File(p.join(webDir.path, 'index.html'))
            .writeAsStringSync('<html>SPA</html>');
        final dek = Uint8List.fromList(List<int>.generate(32, (i) => i + 11));
        final backend = _FakeBackend(dek);
        final auth = WebAuthService(db: db, pinProvider: () => '123456');
        final server = WebAccessServer(
          webClientDir: webDir,
          auth: auth,
          backend: backend,
          port: 0,
          version: 'test',
        );
        await server.start();
        addTearDown(server.stop);
        final base = 'http://127.0.0.1:${server.actualPort}';
        final webKey = WebCrypto.webApiKeyFromDek(dek);

        final health = await _http('GET', '$base/api/v1/health');
        expect(health.status, 200);
        expect(jsonDecode(utf8.decode(health.body))['status'], 'ok');
        expect(health.headers['x-frame-options'], 'DENY');
        expect(health.headers['cache-control'], contains('no-store'));

        // Oversized public auth bodies are rejected before PIN verification.
        final tooBig = await _http(
          'POST',
          '$base/api/v1/auth/prepare',
          headers: {'content-type': 'application/json'},
          body: utf8.encode('{"pin":"${'0' * 9000}"}'),
        );
        expect(tooBig.status, 413);

        final index = await _http('GET', '$base/');
        expect(index.status, 200);
        expect(utf8.decode(index.body), contains('SPA'));
        final spa = await _http('GET', '$base/registry');
        expect(spa.status, 200);
        expect(utf8.decode(spa.body), contains('SPA'));

        final unauth = await _http('GET', '$base/api/v1/vault');
        expect(unauth.status, 401);

        final badPin = await _http(
          'POST',
          '$base/api/v1/auth/prepare',
          headers: {'content-type': 'application/json'},
          body: utf8.encode(jsonEncode({'pin': '000000'})),
        );
        expect(badPin.status, 401);

        final prepare = await _http(
          'POST',
          '$base/api/v1/auth/prepare',
          headers: {'content-type': 'application/json'},
          body: utf8.encode(jsonEncode({'pin': '123456'})),
        );
        expect(prepare.status, 200);
        final meta = jsonDecode(utf8.decode(prepare.body)) as Map;
        expect(meta['vault_id'], 'vault-1');
        expect(meta['vault_kcv'], WebCrypto.computeKcv(dek));
        expect(meta.containsKey('dek_b64'), isFalse);
        expect(utf8.decode(prepare.body), isNot(contains('Master')));

        final login = await _http(
          'POST',
          '$base/api/v1/auth/login',
          headers: {'content-type': 'application/json'},
          body: utf8.encode(jsonEncode({'pin': '123456'})),
        );
        expect(login.status, 200);
        final token =
            (jsonDecode(utf8.decode(login.body)) as Map)['token'] as String;
        final bearer = {'authorization': 'Bearer $token'};

        final vault = await _http('GET', '$base/api/v1/vault', headers: bearer);
        expect(vault.status, 200);
        final vaultEnc =
            (jsonDecode(utf8.decode(vault.body)) as Map)['enc'] as String;
        final vaultData = await WebCrypto.decryptJson(webKey, vaultEnc) as Map;
        expect((vaultData['documents'] as List).first['title'], 'Документ 1');

        final search = await _http(
          'GET',
          '$base/api/v1/search?q=test',
          headers: bearer,
        );
        expect(search.status, 200);
        final searchEnc =
            (jsonDecode(utf8.decode(search.body)) as Map)['enc'] as String;
        final searchData =
            await WebCrypto.decryptJson(webKey, searchEnc) as Map;
        expect((searchData['items'] as List).first['query'], 'test');

        final releases = await _http(
          'GET',
          '$base/api/v1/releases',
          headers: bearer,
        );
        expect(releases.status, 200);
        final releasesEnc =
            (jsonDecode(utf8.decode(releases.body)) as Map)['enc'] as String;
        final releasesData =
            await WebCrypto.decryptJson(webKey, releasesEnc) as Map;
        expect(releasesData['current_version'], '1.4.5');
        expect(
          (releasesData['releases'] as List).first['tag_name'],
          contains('1.4.5'),
        );

        final detail = await _http(
          'GET',
          '$base/api/v1/documents/d1',
          headers: bearer,
        );
        expect(detail.status, 200);
        final detailEnc =
            (jsonDecode(utf8.decode(detail.body)) as Map)['enc'] as String;
        final detailData =
            await WebCrypto.decryptJson(webKey, detailEnc) as Map;
        expect(detailData['ocr_text'], 'OCR');

        final blob = await _http(
          'GET',
          '$base/api/v1/blobs/blob-12345678',
          headers: bearer,
        );
        expect(blob.status, 200);
        expect(blob.body.sublist(0, 4), [0x44, 0x52, 0x42, 0x31]);

        final page = await _http(
          'GET',
          '$base/api/v1/blobs/blob-12345678/page/2',
          headers: bearer,
        );
        expect(page.status, 200);
        expect(
          await WebCrypto.decryptBytes(webKey, Uint8List.fromList(page.body)),
          [9, 8, 7, 2],
        );

        final export = await _http(
          'GET',
          '$base/api/v1/export?ids=d1&format=zip',
          headers: bearer,
        );
        expect(export.status, 200);
        expect(export.headers['x-docradar-format'], 'zip');
        expect(
          utf8.decode(
            await WebCrypto.decryptBytes(
              webKey,
              Uint8List.fromList(export.body),
            ),
          ),
          'ZIPDATA:zip:d1',
        );

        final uploadEnvelope = await WebCrypto.encryptJson(webKey, {
          'blob_uuid': 'blob-upload-1234',
          'filename': 'scan.png',
          'mime_type': 'image/png',
          'folder_id': null,
          'nonce_b64': 'AA==',
          'sha256': 'a' * 64,
          'size_bytes': 5,
          'plain_bytes': 3,
          'data_b64': base64Encode([
            0x44,
            0x52,
            0x42,
            0x31,
            ...List<int>.filled(20, 7),
          ]),
        });
        final upload = await _http(
          'POST',
          '$base/api/v1/upload',
          headers: {...bearer, 'content-type': 'text/plain'},
          body: utf8.encode(uploadEnvelope),
        );
        expect(upload.status, 200);
        expect(backend.lastUpload?.filename, 'scan.png');
        final uploadEnc =
            (jsonDecode(utf8.decode(upload.body)) as Map)['enc'] as String;
        final uploadData =
            await WebCrypto.decryptJson(webKey, uploadEnc) as Map;
        expect(uploadData['document_id'], 'd-new');

        // Unsafe upload filenames (path separators/control chars) are rejected.
        final badNameEnvelope = await WebCrypto.encryptJson(webKey, {
          'blob_uuid': 'blob-upload-1235',
          'filename': '../evil.png',
          'mime_type': 'image/png',
          'folder_id': null,
          'nonce_b64': 'AA==',
          'sha256': 'a' * 64,
          'size_bytes': 5,
          'plain_bytes': 3,
          'data_b64': base64Encode([
            0x44,
            0x52,
            0x42,
            0x31,
            ...List.filled(20, 7),
          ]),
        });
        final badUpload = await _http(
          'POST',
          '$base/api/v1/upload',
          headers: {...bearer, 'content-type': 'text/plain'},
          body: utf8.encode(badNameEnvelope),
        );
        expect(badUpload.status, 400);
        expect(
          (jsonDecode(utf8.decode(badUpload.body)) as Map)['error'],
          'bad_filename',
        );

        // Logout revokes the token -> 401.
        final logout = await _http(
          'POST',
          '$base/api/v1/auth/logout',
          headers: bearer,
        );
        expect(logout.status, 200);
        expect(
          (await _http('GET', '$base/api/v1/vault', headers: bearer)).status,
          401,
        );

        // New session, then "Выйти везде" revokes all tokens -> 401.
        final login2 = await _http(
          'POST',
          '$base/api/v1/auth/login',
          headers: {'content-type': 'application/json'},
          body: utf8.encode(jsonEncode({'pin': '123456'})),
        );
        final token2 =
            (jsonDecode(utf8.decode(login2.body)) as Map)['token'] as String;
        final bearer2 = {'authorization': 'Bearer $token2'};
        expect(
          (await _http('GET', '$base/api/v1/vault', headers: bearer2)).status,
          200,
        );
        await auth.revokeAll();
        expect(
          (await _http('GET', '$base/api/v1/vault', headers: bearer2)).status,
          401,
        );
        final sessions = await auth.recentSessions();
        expect(sessions.length, 2);
        expect(sessions.every((s) => s.isRevoked == 1), isTrue);
      },
    );

    test('WebAccessServer supports encrypted createFolder and moveDocument', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_web_folders_');
      final db = AppDatabase.memory();
      final dek = Uint8List.fromList(List<int>.generate(32, (i) => i + 7));
      final webKey = WebCrypto.webApiKeyFromDek(dek);
      final auth = WebAuthService(db: db, pinProvider: () => '123456');
      final backend = _FakeBackend(dek);
      final server = WebAccessServer(
        webClientDir: dir,
        auth: auth,
        backend: backend,
        port: 0,
      );
      await server.start();
      addTearDown(() async {
        await server.stop();
        await db.close();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final base = server.localUrl;
      final login = await _http(
        'POST',
        '$base/api/v1/auth/login',
        headers: {'content-type': 'application/json'},
        body: utf8.encode(jsonEncode({'pin': '123456'})),
      );
      final token =
          (jsonDecode(utf8.decode(login.body)) as Map)['token'] as String;
      final headers = {
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
      };

      final folderEnv = await WebCrypto.encryptJson(webKey, {
        'name': 'Новая папка',
      });
      final folderResp = await _http(
        'POST',
        '$base/api/v1/folders',
        headers: headers,
        body: utf8.encode(jsonEncode({'enc': folderEnv})),
      );
      expect(folderResp.status, 200);
      final folderEnc =
          (jsonDecode(utf8.decode(folderResp.body)) as Map)['enc'] as String;
      final folderData =
          await WebCrypto.decryptJson(webKey, folderEnc) as Map;
      expect(folderData['name'], 'Новая папка');

      final moveEnv = await WebCrypto.encryptJson(webKey, {
        'folder_id': 'f-new',
        'is_archived': true,
      });
      final moveResp = await _http(
        'POST',
        '$base/api/v1/documents/d1/move',
        headers: headers,
        body: utf8.encode(jsonEncode({'enc': moveEnv})),
      );
      expect(moveResp.status, 200);
      final moveEnc =
          (jsonDecode(utf8.decode(moveResp.body)) as Map)['enc'] as String;
      final moveData = await WebCrypto.decryptJson(webKey, moveEnc) as Map;
      expect(moveData['ok'], isTrue);
      expect(moveData['folder_id'], 'f-new');

      final docEnv = await WebCrypto.encryptJson(webKey, {
        'title': 'Новый документ из Web',
        'doc_type': 'contract',
        'doc_number': '101-W',
        'issuer': 'ООО Вектор',
        'folder_id': 'f-new',
      });
      final docResp = await _http(
        'POST',
        '$base/api/v1/documents',
        headers: headers,
        body: utf8.encode(jsonEncode({'enc': docEnv})),
      );
      expect(docResp.status, 200);
      final docEnc =
          (jsonDecode(utf8.decode(docResp.body)) as Map)['enc'] as String;
      final docData = await WebCrypto.decryptJson(webKey, docEnc) as Map;
      expect(docData['id'], 'new-doc-1');
      expect(docData['title'], 'Новый документ из Web');
    });

    test('WebStaticHandler serves SPA fallback for /releases and /web-access', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_spa_routes_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      File(p.join(dir.path, 'index.html')).writeAsStringSync('<html>SPA</html>');
      final handler = WebStaticHandler(webClientDir: dir);
      for (final route in const ['/releases', '/web-access']) {
        final resp = await handler.handle(
          shelf.Request('GET', Uri.parse('http://127.0.0.1$route')),
        );
        expect(resp.statusCode, 200);
        expect(await resp.readAsString(), contains('SPA'));
        expect(resp.headers['x-frame-options'], 'DENY');
        expect(resp.headers['cache-control'], contains('no-store'));
      }
    });

    test('WebVaultBackend.releases falls back to appVersionName/Code without provider', () async {
      final h = await openTestRepo(name: 'web_rel_ver_${DateTime.now().millisecondsSinceEpoch}');
      final vault = VaultManager(
        vaultDir: h.dir,
        crypto: DefaultCryptoService(),
        kdfParams: KdfParams.fast,
      );
      addTearDown(() async {
        await h.dispose();
        vault.lock();
      });
      final backend = WebVaultBackend(
        repo: h.repo,
        vault: vault,
        deviceName: 'Test PC',
        schemaVersion: 5,
      );
      final payload = await backend.releases();
      expect(payload['current_version'], appVersionName);
      expect(payload['current_build'], appVersionCode);
      expect(payload['repo'], 'thodstein/docradar');
    });
  });
}
