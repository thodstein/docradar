import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' as d;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart' as sws;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/archive/on_demand/page_preview_server.dart';
import '../../core/database/app_database.dart';
import '../../core/sync/sync_auth.dart';
import '../../core/sync/sync_merge_engine.dart';
import '../../core/sync/sync_tls.dart';
import '../../core/utils/safe_log.dart';
import '../../data/document_repository.dart';

class PairingSession {
  PairingSession({
    required this.code,
    required this.seed,
    required this.publicKeyB64,
    required this.createdAt,
    required this.expiresAt,
    required this.host,
    required this.port,
    required this.uri,
    required this.payloadJson,
    required this.token,
    required this.certSha256,
    this.macAddress = '',
  });

  final String code;
  final Uint8List seed;
  final String publicKeyB64;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String host;
  final int port;
  final String uri;

  /// JSON payload encoded into the QR code (spec 9.2):
  /// `{v, vault_id, ips, port, cert_sha256, token}` plus the X25519 host key.
  final String payloadJson;

  /// 256-bit one-time pairing token (hex) embedded in [payloadJson].
  final String token;

  /// SHA-256 fingerprint (hex) of the server's self-signed TLS certificate.
  /// Clients pin this exact certificate on every HTTPS/WSS connection.
  final String certSha256;

  /// LAN MAC address of the host adapter (for Wake-on-LAN from Android).
  final String macAddress;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class SyncServerException implements Exception {
  const SyncServerException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _SyncBodyTooLarge implements Exception {
  const _SyncBodyTooLarge();
}

/// LAN sync host (runs on the desktop). Serves the HLC-ordered changelog,
/// accepts merged changes from paired devices, exchanges E2E-encrypted blobs
/// (the DRB1 files are already encrypted with vault subkeys) and performs the
/// QR/X25519 pairing handshake. Everything stays inside the local network.
class SyncServer {
  SyncServer({
    required this.repo,
    required this.deviceName,
    required this.vaultId,
    required this.vaultKcv,
    required this.syncKey,
    required this.schemaVersion,
    this.port = 47653,
    this.tlsDir,
    this.onChanged,
    this.onPairingCompleted,
  });

  final VaultRepository repo;
  final String deviceName;
  final String vaultId;
  final String vaultKcv;
  final Uint8List syncKey;
  final int schemaVersion;
  int port;

  /// Directory where the self-signed TLS identity (`cert.pem` / `key.pem`) is
  /// stored. Defaults to `<vault>/lan_tls`.
  final Directory? tlsDir;
  final void Function()? onChanged;
  final void Function(PairedDevice device)? onPairingCompleted;

  HttpServer? _server;
  Timer? _broadcastTimer;
  PairingSession? _pairing;
  int _pairFailures = 0;
  DateTime? _pairLockedUntil;
  SyncTlsIdentity? _tls;
  final Set<WebSocketChannel> _sockets = {};
  late final Handler _wsConnectionHandler = sws.webSocketHandler((
    socket,
    protocol,
  ) {
    _sockets.add(socket);
    socket.sink.add(jsonEncode({'type': 'hello', 'device': deviceName}));
    socket.stream.listen(
      (_) {},
      onDone: () => _sockets.remove(socket),
      onError: (_) => _sockets.remove(socket),
      cancelOnError: true,
    );
  });

  bool get isRunning => _server != null;
  int get actualPort => _server?.port ?? port;
  PairingSession? get activePairing =>
      _pairing != null && !_pairing!.isExpired ? _pairing : null;

  /// RSA-free ECDSA P-256 self-signed certificate fingerprint (hex) of this
  /// server instance. Empty until [ensureTlsIdentity] / [start] ran.
  String get tlsFingerprintSha256 => _tls?.fingerprintSha256 ?? '';

  Directory get _identityDir =>
      tlsDir ??
      Directory(p.join(p.dirname(repo.blobs.blobsDir.path), 'lan_tls'));

  Future<SyncTlsIdentity> ensureTlsIdentity() async {
    final existing = _tls;
    if (existing != null) return existing;
    final identity = SyncTlsStore.ensure(_identityDir);
    _tls = identity;
    return identity;
  }

  Future<void> start() async {
    if (_server != null) return;
    try {
      final identity = await ensureTlsIdentity();
      // Native paired clients do not need permissive cross-origin headers;
      // omitting CORS prevents random web pages from reading LAN metadata.
      final handler = _handle;
      _server = await shelf_io.serve(
        handler,
        InternetAddress.anyIPv4,
        port,
        securityContext: identity.serverContext(),
      );
      repo.addListener(_scheduleBroadcast);
      SafeLog.info(
        'HTTPS sync server started on port ${_server!.port}',
        name: 'sync',
      );
    } on SocketException {
      throw SyncServerException(
        'Порт $port уже занят. Укажите другой порт в настройках синхронизации.',
      );
    }
  }

  Future<void> stop() async {
    repo.removeListener(_scheduleBroadcast);
    _broadcastTimer?.cancel();
    for (final s in [..._sockets]) {
      try {
        await s.sink.close();
      } catch (_) {}
    }
    _sockets.clear();
    final server = _server;
    _server = null;
    if (server != null) await server.close(force: true);
    _pairing = null;
    SafeLog.info('Sync server stopped', name: 'sync');
  }

  void _scheduleBroadcast() {
    _broadcastTimer?.cancel();
    _broadcastTimer = Timer(const Duration(milliseconds: 150), _broadcast);
  }

  void _broadcast() {
    if (_sockets.isEmpty) return;
    final message = jsonEncode({
      'type': 'changed',
      'ts': DateTime.now().millisecondsSinceEpoch.toDouble(),
    });
    for (final s in [..._sockets]) {
      try {
        s.sink.add(message);
      } catch (_) {
        _sockets.remove(s);
      }
    }
  }

  Response _json(Object body, {int status = 200}) => Response(
    status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  static const int maxSyncBodyBytes = 32 * 1024 * 1024;
  static const int maxPairBodyBytes = 32 * 1024;

  static Future<Uint8List> _readBody(
    Request request, {
    int maxBytes = maxSyncBodyBytes,
  }) async {
    final declared = int.tryParse(request.headers['content-length'] ?? '');
    if (declared != null && declared > maxBytes) {
      throw const _SyncBodyTooLarge();
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (builder.length + chunk.length > maxBytes) {
        throw const _SyncBodyTooLarge();
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<Response> _handle(Request request) async {
    try {
      final method = request.method.toUpperCase();
      final path = request.requestedUri.path;
      final query = request.requestedUri.queryParameters;

      if (path == '/ws') {
        return await _handleWs(request);
      }
      if (method == 'GET' && path == '/api/v1/handshake') {
        return _json(await buildHandshake());
      }
      if (method == 'POST' && path == '/api/v1/pair/complete') {
        return await _pairComplete(
          await _readBody(request, maxBytes: maxPairBodyBytes),
        );
      }

      final int maxBody = method == 'PUT' && path.startsWith('/api/v1/blobs/')
          ? 8 * 1024 * 1024
          : maxSyncBodyBytes;
      final bool hasBody = method != 'GET' && method != 'HEAD';
      if (hasBody) {
        // Reject missing/stale/unknown/revoked credentials before buffering a
        // potentially large request body (unauthenticated memory/bandwidth
        // DoS protection). HMAC over the body is still verified below.
        final pre = await _preAuthenticate(request);
        if (pre.error != null) {
          return _json({'error': pre.error}, status: pre.status);
        }
      }
      final Uint8List body = hasBody
          ? await _readBody(request, maxBytes: maxBody)
          : Uint8List(0);
      final auth = await _authenticate(
        request,
        method: method,
        path: path,
        body: body,
      );
      if (auth.error != null) {
        return _json({'error': auth.error}, status: auth.status);
      }
      final device = auth.device!;

      if (method == 'GET' && path == '/api/v1/ping') {
        return _json({
          'ok': true,
          'device': deviceName,
          'time': DateTime.now().millisecondsSinceEpoch,
        });
      }
      if (method == 'GET' && path == '/api/v1/changes') {
        return await _getChanges(
          query,
          requesterDeviceId: (device['device_id'] ?? '').toString(),
        );
      }
      if (method == 'POST' && path == '/api/v1/changes') {
        return await _postChanges(body, device);
      }
      final pageRoute = PagePreviewServer.parsePath(path);
      if (method == 'GET' && pageRoute != null) {
        return await _getPagePreview(
          pageRoute.blobUuid,
          pageRoute.pageIndex,
          query,
        );
      }
      if (path.startsWith('/api/v1/blobs/')) {
        final uuid = path.substring('/api/v1/blobs/'.length);
        if (method == 'GET')
          return await _getBlob(uuid, rangeHeader: request.headers['range']);
        if (method == 'PUT') {
          return await _putBlob(
            uuid,
            body,
            expectedSha256: request.headers['x-content-sha256'],
            contentRange: request.headers['content-range'],
          );
        }
      }
      return _json({'error': 'not_found'}, status: 404);
    } on _SyncBodyTooLarge {
      return _json({'error': 'payload_too_large'}, status: 413);
    } catch (e, st) {
      SafeLog.error(
        'Sync server request failed',
        error: e,
        stackTrace: st,
        name: 'sync',
      );
      return _json({'error': 'internal_error'}, status: 500);
    }
  }

  Future<Map<String, dynamic>> buildHandshake() async {
    final latestRows = await repo.db
        .customSelect('SELECT MAX(hlc_ts) AS m FROM sync_changelog')
        .get();
    final latest = latestRows.isEmpty
        ? ''
        : (latestRows.first.data['m'] ?? '').toString();
    final pending = await repo.db
        .customSelect(
          "SELECT COUNT(*) AS c FROM sync_blob_queue WHERE direction = 'upload' AND status IN ('queued','failed','in_progress')",
        )
        .getSingle();
    return {
      'schema_version': schemaVersion,
      'latest_hlc': latest,
      'pending_blobs_count': (pending.data['c'] as num?)?.toInt() ?? 0,
      'vault_id': vaultId,
      'vault_kcv': vaultKcv,
      'device_id': repo.deviceId,
      'device_name': deviceName,
      'server_time': DateTime.now().millisecondsSinceEpoch,
    };
  }

  // ---------------------------------------------------------------------------
  // Pairing
  // ---------------------------------------------------------------------------

  Future<PairingSession> createPairing({String? hostOverride}) async {
    final kp = await PairCrypto.generateKeyPair();
    final code = SyncAuth.randomCode();
    final now = DateTime.now();
    final host = hostOverride ?? await detectLocalIp();
    final mac = await detectLocalMac(host: host);
    final actual = _server?.port ?? port;
    final identity = await ensureTlsIdentity();
    final tokenBytes = Uint8List(32);
    final rng = Random.secure();
    for (var i = 0; i < tokenBytes.length; i++) {
      tokenBytes[i] = rng.nextInt(256);
    }
    final token = tokenBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final uri = Uri(
      scheme: 'docradar',
      host: 'pair',
      queryParameters: {
        'h': host,
        'p': '$actual',
        'c': code,
        'k': kp.publicKeyB64,
        'v': vaultId,
        'n': deviceName,
        'f': identity.fingerprintSha256,
        't': token,
        if (mac.isNotEmpty) 'm': mac,
      },
    ).toString();
    final fingerprint = identity.fingerprintSha256;
    final payloadJson = jsonEncode({
      'v': 1,
      'vault_id': vaultId,
      'ips': [host],
      'port': actual,
      'cert_sha256': fingerprint,
      'token': token,
      'code': code,
      'k': kp.publicKeyB64,
      'n': deviceName,
      if (mac.isNotEmpty) 'mac': mac,
    });
    _pairFailures = 0;
    _pairLockedUntil = null;
    final session = PairingSession(
      code: code,
      seed: kp.seed,
      publicKeyB64: kp.publicKeyB64,
      createdAt: now,
      // One-time QR code lives for 120 seconds per the pairing spec (9.2).
      expiresAt: now.add(const Duration(seconds: 120)),
      host: host,
      port: actual,
      uri: uri,
      payloadJson: payloadJson,
      token: token,
      certSha256: fingerprint,
      macAddress: mac,
    );
    _pairing = session;
    return session;
  }

  static Future<String> detectLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.'))
            return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  /// Picks a LAN MAC address of this PC so the Android client can send
  /// Wake-on-LAN packets. Windows uses `getmac`, Linux reads sysfs, macOS uses
  /// `ifconfig`; failures simply return an empty string (WoL stays hidden).
  static Future<String> detectLocalMac({String? host}) async {
    String normalize(String raw) {
      final compact = raw.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
      if (compact.length != 12) return '';
      final groups = <String>[];
      for (var i = 0; i < 12; i += 2) {
        groups.add(compact.substring(i, i + 2));
      }
      final mac = groups.join(':');
      return mac == '00:00:00:00:00:00' ? '' : mac;
    }

    try {
      final target = host ?? await detectLocalIp();
      if (Platform.isWindows) {
        // Prefer the adapter that actually owns the LAN IP; getmac alone may
        // return a virtual/VPN adapter first.
        if (RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(target)) {
          final ps = await Process.run('powershell', [
            '-NoProfile',
            '-Command',
            "(Get-NetIPAddress -AddressFamily IPv4 -IPAddress '$target' -ErrorAction SilentlyContinue | Get-NetAdapter -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty MacAddress)",
          ]);
          if (ps.exitCode == 0) {
            final mac = normalize(ps.stdout.toString());
            if (mac.isNotEmpty) return mac;
          }
        }
        final result = await Process.run('getmac', ['/fo', 'csv', '/nh']);
        if (result.exitCode == 0) {
          final text = result.stdout.toString();
          final pattern = RegExp(r'([0-9A-Fa-f]{2}(?:-[0-9A-Fa-f]{2}){5})');
          for (final line in text.split(RegExp(r'\r?\n'))) {
            final match = pattern.firstMatch(line);
            if (match == null) continue;
            final mac = normalize(match.group(1)!);
            if (mac.isNotEmpty) return mac;
          }
        }
      } else if (Platform.isLinux) {
        try {
          final ifaces = await NetworkInterface.list(
            type: InternetAddressType.IPv4,
            includeLoopback: false,
          );
          for (final iface in ifaces) {
            if (!iface.addresses.any((a) => a.address == target)) continue;
            final addr = File('/sys/class/net/${iface.name}/address');
            if (!addr.existsSync()) continue;
            final mac = normalize(addr.readAsStringSync());
            if (mac.isNotEmpty) return mac;
          }
        } catch (_) {}
        final netDir = Directory('/sys/class/net');
        if (netDir.existsSync()) {
          for (final entity in netDir.listSync()) {
            final addr = File('${entity.path}/address');
            if (!addr.existsSync()) continue;
            final mac = normalize(addr.readAsStringSync());
            if (mac.isNotEmpty) return mac;
          }
        }
      } else if (Platform.isMacOS) {
        final result = await Process.run('ifconfig', const []);
        if (result.exitCode == 0) {
          final match = RegExp(r'\bether\s+([0-9A-Fa-f:]{17})')
              .firstMatch(result.stdout.toString());
          if (match != null) {
            final mac = normalize(match.group(1)!);
            if (mac.isNotEmpty) return mac;
          }
        }
      }
    } catch (_) {}
    return '';
  }

  Future<Response> _pairComplete(Uint8List bodyBytes) async {
    final nowLock = DateTime.now();
    final lockedUntil = _pairLockedUntil;
    if (lockedUntil != null && nowLock.isBefore(lockedUntil)) {
      return _json({
        'error': 'too_many_attempts',
        'message': 'Слишком много неверных попыток. Создайте новый QR-код.',
      }, status: 429);
    }
    final session = _pairing;
    if (session == null || session.isExpired) {
      return _json({
        'error': 'pairing_expired',
        'message': 'Код сопряжения истёк. Создайте новый QR-код.',
      }, status: 410);
    }
    Map<String, dynamic> body;
    try {
      body = (jsonDecode(utf8.decode(bodyBytes)) as Map)
          .cast<String, dynamic>();
    } catch (_) {
      return _json({'error': 'bad_request'}, status: 400);
    }
    final code = (body['code'] ?? '').toString();
    final token = (body['pairing_token'] ?? body['token'] ?? '').toString();
    final codeOk =
        code.isNotEmpty && SyncAuth.constantTimeEquals(code, session.code);
    final tokenOk =
        token.isNotEmpty && SyncAuth.constantTimeEquals(token, session.token);
    // Current QR codes carry both the 6-digit code and a 256-bit one-time
    // token; requiring both closes 6-digit brute force. Legacy QRs without a
    // token (empty) still require the code.
    final matched = session.token.isNotEmpty ? (codeOk && tokenOk) : codeOk;
    if (!matched) {
      _pairFailures++;
      if (_pairFailures >= 5) {
        _pairLockedUntil = nowLock.add(const Duration(seconds: 60));
        _pairing = null;
      }
      return _json({
        'error': _pairFailures >= 5 ? 'too_many_attempts' : 'wrong_code',
        'message': 'Неверный код сопряжения.',
      }, status: _pairFailures >= 5 ? 429 : 403);
    }
    try {
      final clientPub = body['client_pub'].toString();
      final shared = await PairCrypto.sharedKey(
        seed: session.seed,
        remotePublicKeyB64: clientPub,
      );
      final aad = utf8.encode('pair|${session.code}|$vaultId');
      final dek = repo.dek;
      final bundle = await PairCrypto.encryptJson(shared, {
        'dek_b64': base64Encode(dek),
        'vault_id': vaultId,
        'vault_kcv': vaultKcv,
        'device_name': deviceName,
        'schema_version': schemaVersion,
      }, aad: aad);
      final deviceId = body['device_id'].toString();
      final deviceNameIn = (body['device_name'] ?? 'Устройство').toString();
      final platform = (body['platform'] ?? 'unknown').toString();
      if (deviceId.length < 6 || deviceId == repo.deviceId) {
        return _json({'error': 'bad_device'}, status: 400);
      }
      final fingerprint = SyncAuth.sha256Hex(base64Decode(clientPub));
      final now = DateTime.now().millisecondsSinceEpoch;
      final existing = await (repo.db.select(
        repo.db.pairedDevices,
      )..where((t) => t.deviceId.equals(deviceId))).getSingleOrNull();
      await repo.db
          .into(repo.db.pairedDevices)
          .insertOnConflictUpdate(
            PairedDevicesCompanion.insert(
              deviceId: deviceId,
              deviceName: deviceNameIn,
              platform: platform,
              certFingerprintSha256: fingerprint,
              lastKnownIp: d.Value(session.host),
              lastKnownPort: d.Value(session.port),
              lastPulledHlc: d.Value(existing?.lastPulledHlc ?? ''),
              lastPushedHlc: d.Value(existing?.lastPushedHlc ?? ''),
              lastSyncAt: d.Value(existing?.lastSyncAt),
              isRevoked: const d.Value(0),
              deviceRole: d.Value(
                existing?.deviceRole ??
                    ((platform.toLowerCase().contains('android') ||
                            platform.toLowerCase().contains('ios'))
                        ? 'on_demand_client'
                        : 'primary_vault'),
              ),
              createdAt: existing?.createdAt ?? now,
            ),
          );
      _pairing = null;
      _pairFailures = 0;
      _pairLockedUntil = null;
      final paired = await (repo.db.select(
        repo.db.pairedDevices,
      )..where((t) => t.deviceId.equals(deviceId))).getSingle();
      SafeLog.info('Device paired: ${paired.platform}', name: 'sync');
      onPairingCompleted?.call(paired);
      _broadcast();
      return _json({
        'ok': true,
        'vault_id': vaultId,
        'device_id': repo.deviceId,
        'device_name': deviceName,
        'platform': Platform.operatingSystem,
        'schema_version': schemaVersion,
        'server_time': now,
        'nonce_b64': bundle.nonceB64,
        'cipher_b64': bundle.cipherB64,
        'mac_b64': bundle.macB64,
      });
    } catch (e) {
      SafeLog.warn('Pairing failed: ${e.runtimeType}', name: 'sync');
      return _json({
        'error': 'pair_failed',
        'message':
            'Не удалось завершить сопряжение. Проверьте код и повторите.',
      }, status: 400);
    }
  }

  // ---------------------------------------------------------------------------
  // Auth
  // ---------------------------------------------------------------------------

  Future<({String? error, int status})> _preAuthenticate(
    Request request,
  ) async {
    final deviceId = request.headers['x-docradar-device'];
    final ts = int.tryParse(request.headers['x-docradar-ts'] ?? '');
    final sig = request.headers['x-docradar-sig'];
    if (deviceId == null || ts == null || sig == null) {
      return (error: 'missing_auth', status: 401);
    }
    if (!SyncAuth.isFresh(ts)) {
      return (error: 'stale_timestamp', status: 401);
    }
    final rows = await repo.db
        .customSelect(
          'SELECT device_id FROM paired_devices WHERE device_id = ? AND is_revoked = 0 LIMIT 1',
          variables: [d.Variable(deviceId)],
        )
        .get();
    if (rows.isEmpty) {
      return (error: 'unknown_device', status: 403);
    }
    return (error: null, status: 200);
  }

  Future<({Map<String, dynamic>? device, String? error, int status})>
  _authenticate(
    Request request, {
    required String method,
    required String path,
    required List<int> body,
  }) async {
    final deviceId = request.headers['x-docradar-device'];
    final ts = int.tryParse(request.headers['x-docradar-ts'] ?? '');
    final sig = request.headers['x-docradar-sig'];
    if (deviceId == null || ts == null || sig == null) {
      return (device: null, error: 'missing_auth', status: 401);
    }
    if (!SyncAuth.isFresh(ts)) {
      return (device: null, error: 'stale_timestamp', status: 401);
    }
    final rows = await repo.db
        .customSelect(
          'SELECT * FROM paired_devices WHERE device_id = ? AND is_revoked = 0 LIMIT 1',
          variables: [d.Variable(deviceId)],
        )
        .get();
    if (rows.isEmpty) {
      return (device: null, error: 'unknown_device', status: 403);
    }
    final ok = SyncAuth.verify(
      syncKey: syncKey,
      deviceId: deviceId,
      tsMs: ts,
      method: method,
      path: path,
      body: body,
      signature: sig,
    );
    if (!ok) {
      return (device: null, error: 'bad_signature', status: 403);
    }
    return (device: rows.first.data, error: null, status: 200);
  }

  // ---------------------------------------------------------------------------
  // Changelog endpoints
  // ---------------------------------------------------------------------------

  Future<Response> _getChanges(
    Map<String, String> query, {
    required String requesterDeviceId,
  }) async {
    final since = query['since'] ?? '';
    final limit = (int.tryParse(query['limit'] ?? '') ?? 300).clamp(1, 1000);
    final rows = await repo.db
        .customSelect(
          'SELECT * FROM sync_changelog WHERE hlc_ts > ? AND origin_device_id != ? ORDER BY hlc_ts ASC LIMIT ?',
          variables: [
            d.Variable(since),
            d.Variable(requesterDeviceId),
            d.Variable(limit),
          ],
        )
        .get();
    final entries = <Map<String, dynamic>>[];
    for (final row in rows) {
      final data = row.data;
      Object? payload;
      try {
        payload = jsonDecode((data['payload_json'] ?? '{}').toString());
      } catch (_) {
        payload = const <String, dynamic>{};
      }
      entries.add(
        ChangelogEntry(
          hlcTs: data['hlc_ts'].toString(),
          entityType: data['entity_type'].toString(),
          entityId: data['entity_id'].toString(),
          operation: data['operation'].toString(),
          payload: ((payload as Map?) ?? const {}).cast<String, dynamic>(),
          originDeviceId: data['origin_device_id'].toString(),
        ).toJson(),
      );
    }
    return _json({
      'entries': entries,
      'ack_hlc': entries.isEmpty ? since : entries.last['hlc_ts'],
      'has_more': rows.length == limit,
    });
  }

  Future<Response> _postChanges(
    Uint8List bodyBytes,
    Map<String, dynamic> device,
  ) async {
    Map<String, dynamic> body;
    try {
      body = (jsonDecode(utf8.decode(bodyBytes)) as Map)
          .cast<String, dynamic>();
    } catch (_) {
      return _json({'error': 'bad_request'}, status: 400);
    }
    final rawEntries = (body['entries'] as List?) ?? const [];
    final entries = <ChangelogEntry>[];
    for (final raw in rawEntries) {
      try {
        entries.add(
          ChangelogEntry.fromJson((raw as Map).cast<String, dynamic>()),
        );
      } catch (_) {}
    }
    final remoteName =
        (body['device_name'] ?? device['device_name'] ?? 'Устройство')
            .toString();
    final engine = SyncMergeEngine();
    final result = await repo.db.transaction(() async {
      final r = await engine.applyEntries(
        repo.db,
        entries,
        localDeviceId: repo.deviceId,
        remoteDeviceName: remoteName,
        clock: repo.clock,
      );
      return r;
    });
    if (result.appliedCount > 0) {
      repo.notifyExternalChange();
    }
    return _json({
      'applied_count': result.appliedCount,
      'conflicts_count': result.conflictCount,
      'ack_hlc': result.ackHlc,
      'conflicts': result.conflicts,
    });
  }

  // ---------------------------------------------------------------------------
  // Blob endpoints (DRB1 ciphertext is already E2E encrypted with vault subkeys)
  // ---------------------------------------------------------------------------

  static final _uuidPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  /// Serves an encrypted blob. Supports `Range: bytes=N-` for resumable
  /// downloads after a Wi-Fi drop and reports the whole-file `SHA-256` in
  /// `X-Content-SHA256` (section 9.5 of the specification).
  /// `GET /api/v1/blobs/{uuid}/page/{n}?dpi=120&format=webp`
  /// Renders one page offline in an isolate and returns compressed bytes.
  Future<Response> _getPagePreview(
    String uuid,
    int pageIndex,
    Map<String, String> query,
  ) async {
    if (!_uuidPattern.hasMatch(uuid))
      return _json({'error': 'bad_uuid'}, status: 400);
    final dpi = int.tryParse(query['dpi'] ?? '') ?? 120;
    final format = (query['format'] ?? 'webp').toLowerCase();
    final result = await PagePreviewServer.render(
      repo: repo,
      blobUuid: uuid,
      pageIndex: pageIndex,
      dpi: dpi,
      format: format,
    );
    if (result == null) {
      return _json({'error': 'page_not_available'}, status: 404);
    }
    return Response.ok(
      result.bytes,
      headers: {
        'content-type': result.mimeType,
        'content-length': '${result.bytes.length}',
        'cache-control': 'private, max-age=300',
      },
    );
  }

  Future<Response> _getBlob(String uuid, {String? rangeHeader}) async {
    if (!_uuidPattern.hasMatch(uuid))
      return _json({'error': 'bad_uuid'}, status: 400);
    final file = repo.blobs.blobFile(uuid);
    if (!file.existsSync())
      return _json({'error': 'blob_not_found'}, status: 404);
    final bytes = await file.readAsBytes();
    final total = bytes.length;
    final etag = sha256.convert(bytes).toString();
    var start = 0;
    var partial = false;
    if (rangeHeader != null) {
      final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(rangeHeader.trim());
      if (m != null) {
        start = int.parse(m.group(1)!);
        if (start >= total) {
          return Response(
            416,
            body: '',
            headers: {
              'content-range': 'bytes */$total',
              'x-content-sha256': etag,
            },
          );
        }
        partial = true;
      }
    }
    final slice = partial ? Uint8List.sublistView(bytes, start) : bytes;
    return Response(
      partial ? 206 : 200,
      body: slice,
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': '${slice.length}',
        'accept-ranges': 'bytes',
        'x-content-sha256': etag,
        if (partial) 'content-range': 'bytes $start-${total - 1}/$total',
      },
    );
  }

  static const _drb1Magic = [0x44, 0x52, 0x42, 0x31];

  static bool _looksLikeDrb1Header(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == _drb1Magic[0] &&
      bytes[1] == _drb1Magic[1] &&
      bytes[2] == _drb1Magic[2] &&
      bytes[3] == _drb1Magic[3];

  Future<void> _finalizeBlob(
    String uuid,
    File part,
    File target,
    int size,
  ) async {
    if (target.existsSync()) await target.delete();
    await part.rename(target.path);
    final pending = await repo.db
        .customSelect(
          'SELECT id FROM attachments WHERE blob_uuid = ? AND local_state = ? AND is_deleted = 0',
          variables: [d.Variable(uuid), d.Variable('missing')],
        )
        .get();
    if (pending.isNotEmpty) {
      await repo.db.customStatement(
        "UPDATE attachments SET local_state = 'available', is_cached_locally = 1 WHERE blob_uuid = ? AND local_state = ? AND is_deleted = 0",
        [uuid, 'missing'],
      );
      repo.notifyExternalChange();
    }
    // Primary now stores the uploaded blob: allow mobile LRU/offload.
    await repo.db.customStatement(
      'UPDATE attachments SET synced_to_primary = 1, is_cached_locally = 1, last_accessed_at = ? WHERE blob_uuid = ?',
      [DateTime.now().millisecondsSinceEpoch, uuid],
    );
    // Attach metadata for `received_bytes`.
    SafeLog.info('Blob uploaded ($size bytes)', name: 'sync');
  }

  /// Stores an encrypted DRB1 blob. Supports both single-shot PUT and chunked
  /// uploads with `Content-Range: bytes start-end/total` (1 MB chunks, spec
  /// 9.3): chunks are appended into `<uuid>.enc.part`, and once every byte has
  /// arrived the whole file is verified (DRB1 magic + `X-Content-SHA256`) and
  /// atomically renamed into place.
  Future<Response> _putBlob(
    String uuid,
    Uint8List bytes, {
    String? expectedSha256,
    String? contentRange,
  }) async {
    if (!_uuidPattern.hasMatch(uuid))
      return _json({'error': 'bad_uuid'}, status: 400);
    final dir = repo.blobs.blobsDir;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final target = repo.blobs.blobFile(uuid);
    final tmp = File('${target.path}.part');

    int? rangeStart;
    int? rangeEnd;
    int? rangeTotal;
    if (contentRange != null && contentRange.trim().isNotEmpty) {
      final m = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+)$')
          .firstMatch(contentRange.trim());
      if (m == null) return _json({'error': 'bad_content_range'}, status: 400);
      rangeStart = int.parse(m.group(1)!);
      rangeEnd = int.parse(m.group(2)!);
      rangeTotal = int.parse(m.group(3)!);
      if (rangeTotal <= 0 || rangeStart > rangeEnd || rangeEnd >= rangeTotal) {
        return _json({'error': 'bad_content_range'}, status: 400);
      }
      if (bytes.length != rangeEnd - rangeStart + 1) {
        return _json({'error': 'bad_chunk_size'}, status: 400);
      }
      var current = tmp.existsSync() ? await tmp.length() : 0;
      if (rangeStart == 0) {
        // Restart from the beginning: drop any stale partial file.
        await tmp.writeAsBytes(bytes, flush: true);
        current = bytes.length;
      } else {
        if (current != rangeStart) {
          // Gap or stale partial — tell the client where to resume from.
          return _json({
            'error': 'bad_range',
            'received_bytes': current,
          }, status: 409);
        }
        await tmp.writeAsBytes(bytes, mode: FileMode.append, flush: true);
        current = rangeStart + bytes.length;
      }
      if (current < rangeTotal) {
        return _json({
          'status': 'partial',
          'received_bytes': current,
          'total_bytes': rangeTotal,
        });
      }
      if (current != rangeTotal) {
        await tmp.delete();
        return _json({'error': 'bad_chunk_size'}, status: 400);
      }
      final assembled = await tmp.readAsBytes();
      if (!_looksLikeDrb1Header(assembled) || assembled.length < 21) {
        await tmp.delete();
        return _json({'error': 'bad_blob_format'}, status: 400);
      }
      if (expectedSha256 != null &&
          expectedSha256.isNotEmpty &&
          sha256.convert(assembled).toString() != expectedSha256) {
        await tmp.delete();
        return _json({'error': 'bad_checksum'}, status: 400);
      }
      await _finalizeBlob(uuid, tmp, target, assembled.length);
      return _json({
        'ok': true,
        'status': 'completed',
        'received_bytes': assembled.length,
        'size': assembled.length,
      });
    }

    // Single-shot upload.
    if (!_looksLikeDrb1Header(bytes) || bytes.length < 21) {
      return _json({'error': 'bad_blob_format'}, status: 400);
    }
    if (expectedSha256 != null &&
        expectedSha256.isNotEmpty &&
        sha256.convert(bytes).toString() != expectedSha256) {
      return _json({'error': 'bad_checksum'}, status: 400);
    }
    await tmp.writeAsBytes(bytes, flush: true);
    await _finalizeBlob(uuid, tmp, target, bytes.length);
    return _json({
      'ok': true,
      'status': 'completed',
      'received_bytes': bytes.length,
      'size': bytes.length,
    });
  }

  // ---------------------------------------------------------------------------
  // WebSocket change notifications
  // ---------------------------------------------------------------------------

  Future<Response> _handleWs(Request request) async {
    final q = request.requestedUri.queryParameters;
    final deviceId = q['device'] ?? '';
    final ts = int.tryParse(q['ts'] ?? '') ?? 0;
    final sig = q['sig'] ?? '';
    final rows = await repo.db
        .customSelect(
          'SELECT device_id FROM paired_devices WHERE device_id = ? AND is_revoked = 0 LIMIT 1',
          variables: [d.Variable(deviceId)],
        )
        .get();
    final ok =
        rows.isNotEmpty &&
        SyncAuth.isFresh(ts, windowMs: 120000) &&
        SyncAuth.verify(
          syncKey: syncKey,
          deviceId: deviceId,
          tsMs: ts,
          method: 'GET',
          path: '/ws',
          body: const [],
          signature: sig,
        );
    if (!ok) return Response.forbidden('forbidden');
    return _wsConnectionHandler(request);
  }

  // ---------------------------------------------------------------------------
  // Paired device management
  // ---------------------------------------------------------------------------

  Future<List<PairedDevice>> pairedDevices() async {
    final list = await repo.db.select(repo.db.pairedDevices).get();
    return list..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  Future<void> revokeDevice(String deviceId) async {
    await (repo.db.update(repo.db.pairedDevices)
          ..where((t) => t.deviceId.equals(deviceId)))
        .write(const PairedDevicesCompanion(isRevoked: d.Value(1)));
    SafeLog.info('Paired device revoked', name: 'sync');
  }

  Future<void> unrevokeDevice(String deviceId) async {
    await (repo.db.update(repo.db.pairedDevices)
          ..where((t) => t.deviceId.equals(deviceId)))
        .write(const PairedDevicesCompanion(isRevoked: d.Value(0)));
  }

  Future<void> removeDevice(String deviceId) async {
    await (repo.db.delete(
      repo.db.pairedDevices,
    )..where((t) => t.deviceId.equals(deviceId))).go();
  }
}
