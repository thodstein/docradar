import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart' as sws;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/database/app_database.dart';
import '../../core/sync/sync_auth.dart';
import '../../core/sync/sync_merge_engine.dart';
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
  });

  final String code;
  final Uint8List seed;
  final String publicKeyB64;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String host;
  final int port;
  final String uri;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class SyncServerException implements Exception {
  const SyncServerException(this.message);
  final String message;
  @override
  String toString() => message;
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
  final void Function()? onChanged;
  final void Function(PairedDevice device)? onPairingCompleted;

  HttpServer? _server;
  Timer? _broadcastTimer;
  PairingSession? _pairing;
  final Set<WebSocketChannel> _sockets = {};
  late final Handler _wsConnectionHandler = sws.webSocketHandler((socket, protocol) {
    _sockets.add(socket);
    socket.sink.add(jsonEncode({'type': 'hello', 'device': deviceName}));
    socket.stream.listen((_) {}, onDone: () => _sockets.remove(socket), onError: (_) => _sockets.remove(socket), cancelOnError: true);
  });

  bool get isRunning => _server != null;
  int get actualPort => _server?.port ?? port;
  PairingSession? get activePairing => _pairing != null && !_pairing!.isExpired ? _pairing : null;

  Future<void> start() async {
    if (_server != null) return;
    try {
      final handler = Pipeline().addMiddleware(_cors()).addHandler(_handle);
      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
      repo.addListener(_scheduleBroadcast);
      SafeLog.info('Sync server started on port ${_server!.port}', name: 'sync');
    } on SocketException {
      throw SyncServerException('Порт $port уже занят. Укажите другой порт в настройках синхронизации.');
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
    final message = jsonEncode({'type': 'changed', 'ts': DateTime.now().millisecondsSinceEpoch.toDouble()});
    for (final s in [..._sockets]) {
      try {
        s.sink.add(message);
      } catch (_) {
        _sockets.remove(s);
      }
    }
  }

  Middleware _cors() => (inner) => (request) async {
        if (request.method == 'OPTIONS') {
          return Response.ok('', headers: _corsHeaders);
        }
        final response = await inner(request);
        return response.change(headers: _corsHeaders);
      };

  static const _corsHeaders = {
    'access-control-allow-origin': '*',
    'access-control-allow-methods': 'GET, POST, PUT, OPTIONS',
    'access-control-allow-headers': 'content-type, x-docradar-device, x-docradar-ts, x-docradar-sig',
  };

  Response _json(Object body, {int status = 200}) => Response(
        status,
        body: jsonEncode(body),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  static Future<Uint8List> _readBody(Request request) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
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
        return await _pairComplete(await _readBody(request));
      }

      final Uint8List body = method == 'GET' || method == 'HEAD' ? Uint8List(0) : await _readBody(request);
      final auth = await _authenticate(request, method: method, path: path, body: body);
      if (auth.error != null) {
        return _json({'error': auth.error}, status: auth.status);
      }
      final device = auth.device!;

      if (method == 'GET' && path == '/api/v1/ping') {
        return _json({'ok': true, 'device': deviceName, 'time': DateTime.now().millisecondsSinceEpoch});
      }
      if (method == 'GET' && path == '/api/v1/changes') {
        return await _getChanges(query, requesterDeviceId: (device['device_id'] ?? '').toString());
      }
      if (method == 'POST' && path == '/api/v1/changes') {
        return await _postChanges(body, device);
      }
      if (path.startsWith('/api/v1/blobs/')) {
        final uuid = path.substring('/api/v1/blobs/'.length);
        if (method == 'GET') return await _getBlob(uuid);
        if (method == 'PUT') return await _putBlob(uuid, body);
      }
      return _json({'error': 'not_found'}, status: 404);
    } catch (e, st) {
      SafeLog.error('Sync server request failed', error: e, stackTrace: st, name: 'sync');
      return _json({'error': 'internal_error'}, status: 500);
    }
  }

  Future<Map<String, dynamic>> buildHandshake() async {
    final rows = await repo.db.customSelect('SELECT COUNT(*) AS c FROM sync_changelog').getSingle();
    final latestRows = await repo.db.customSelect('SELECT MAX(hlc_ts) AS m FROM sync_changelog').get();
    final latest = latestRows.isEmpty ? '' : (latestRows.first.data['m'] ?? '').toString();
    return {
      'schema_version': schemaVersion,
      'latest_hlc': latest,
      'pending_blobs_count': (rows.data['c'] as num?)?.toInt() ?? 0,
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
    final actual = _server?.port ?? port;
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
      },
    ).toString();
    final session = PairingSession(
      code: code,
      seed: kp.seed,
      publicKeyB64: kp.publicKeyB64,
      createdAt: now,
      expiresAt: now.add(const Duration(minutes: 10)),
      host: host,
      port: actual,
      uri: uri,
    );
    _pairing = session;
    return session;
  }

  static Future<String> detectLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.')) return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  Future<Response> _pairComplete(Uint8List bodyBytes) async {
    final session = _pairing;
    if (session == null || session.isExpired) {
      return _json({'error': 'pairing_expired', 'message': 'Код сопряжения истёк. Создайте новый QR-код.'}, status: 410);
    }
    Map<String, dynamic> body;
    try {
      body = (jsonDecode(utf8.decode(bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {
      return _json({'error': 'bad_request'}, status: 400);
    }
    final code = (body['code'] ?? '').toString();
    if (!SyncAuth.constantTimeEquals(code, session.code)) {
      return _json({'error': 'wrong_code', 'message': 'Неверный код сопряжения.'}, status: 403);
    }
    try {
      final clientPub = body['client_pub'].toString();
      final shared = await PairCrypto.sharedKey(seed: session.seed, remotePublicKeyB64: clientPub);
      final aad = utf8.encode('pair|${session.code}|$vaultId');
      final dek = repo.dek;
      final bundle = await PairCrypto.encryptJson(
        shared,
        {
          'dek_b64': base64Encode(dek),
          'vault_id': vaultId,
          'vault_kcv': vaultKcv,
          'device_name': deviceName,
          'schema_version': schemaVersion,
        },
        aad: aad,
      );
      final deviceId = body['device_id'].toString();
      final deviceNameIn = (body['device_name'] ?? 'Устройство').toString();
      final platform = (body['platform'] ?? 'unknown').toString();
      if (deviceId.length < 6 || deviceId == repo.deviceId) {
        return _json({'error': 'bad_device'}, status: 400);
      }
      final fingerprint = SyncAuth.sha256Hex(base64Decode(clientPub));
      final now = DateTime.now().millisecondsSinceEpoch;
      final existing = await (repo.db.select(repo.db.pairedDevices)..where((t) => t.deviceId.equals(deviceId))).getSingleOrNull();
      await repo.db.into(repo.db.pairedDevices).insertOnConflictUpdate(PairedDevicesCompanion.insert(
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
            createdAt: existing?.createdAt ?? now,
          ));
      _pairing = null;
      final paired = await (repo.db.select(repo.db.pairedDevices)..where((t) => t.deviceId.equals(deviceId))).getSingle();
      SafeLog.info('Device paired: ${paired.platform}', name: 'sync');
      onPairingCompleted?.call(paired);
      _broadcast();
      return _json({
        'ok': true,
        'vault_id': vaultId,
        'device_id': repo.deviceId,
        'device_name': deviceName,
        'schema_version': schemaVersion,
        'server_time': now,
        'nonce_b64': bundle.nonceB64,
        'cipher_b64': bundle.cipherB64,
        'mac_b64': bundle.macB64,
      });
    } catch (e) {
      SafeLog.warn('Pairing failed: ${e.runtimeType}', name: 'sync');
      return _json({'error': 'pair_failed', 'message': 'Не удалось завершить сопряжение. Проверьте код и повторите.'}, status: 400);
    }
  }

  // ---------------------------------------------------------------------------
  // Auth
  // ---------------------------------------------------------------------------

  Future<({Map<String, dynamic>? device, String? error, int status})> _authenticate(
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
    final rows = await repo.db.customSelect('SELECT * FROM paired_devices WHERE device_id = ? AND is_revoked = 0 LIMIT 1', variables: [d.Variable(deviceId)]).get();
    if (rows.isEmpty) {
      return (device: null, error: 'unknown_device', status: 403);
    }
    final ok = SyncAuth.verify(syncKey: syncKey, deviceId: deviceId, tsMs: ts, method: method, path: path, body: body, signature: sig);
    if (!ok) {
      return (device: null, error: 'bad_signature', status: 403);
    }
    return (device: rows.first.data, error: null, status: 200);
  }

  // ---------------------------------------------------------------------------
  // Changelog endpoints
  // ---------------------------------------------------------------------------

  Future<Response> _getChanges(Map<String, String> query, {required String requesterDeviceId}) async {
    final since = query['since'] ?? '';
    final limit = (int.tryParse(query['limit'] ?? '') ?? 300).clamp(1, 1000);
    final rows = await repo.db.customSelect(
      'SELECT * FROM sync_changelog WHERE hlc_ts > ? AND origin_device_id != ? ORDER BY hlc_ts ASC LIMIT ?',
      variables: [d.Variable(since), d.Variable(requesterDeviceId), d.Variable(limit)],
    ).get();
    final entries = <Map<String, dynamic>>[];
    for (final row in rows) {
      final data = row.data;
      Object? payload;
      try {
        payload = jsonDecode((data['payload_json'] ?? '{}').toString());
      } catch (_) {
        payload = const <String, dynamic>{};
      }
      entries.add(ChangelogEntry(
        hlcTs: data['hlc_ts'].toString(),
        entityType: data['entity_type'].toString(),
        entityId: data['entity_id'].toString(),
        operation: data['operation'].toString(),
        payload: ((payload as Map?) ?? const {}).cast<String, dynamic>(),
        originDeviceId: data['origin_device_id'].toString(),
      ).toJson());
    }
    return _json({
      'entries': entries,
      'ack_hlc': entries.isEmpty ? since : entries.last['hlc_ts'],
      'has_more': rows.length == limit,
    });
  }

  Future<Response> _postChanges(Uint8List bodyBytes, Map<String, dynamic> device) async {
    Map<String, dynamic> body;
    try {
      body = (jsonDecode(utf8.decode(bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {
      return _json({'error': 'bad_request'}, status: 400);
    }
    final rawEntries = (body['entries'] as List?) ?? const [];
    final entries = <ChangelogEntry>[];
    for (final raw in rawEntries) {
      try {
        entries.add(ChangelogEntry.fromJson((raw as Map).cast<String, dynamic>()));
      } catch (_) {}
    }
    final remoteName = (body['device_name'] ?? device['device_name'] ?? 'Устройство').toString();
    final engine = SyncMergeEngine();
    final result = await repo.db.transaction(() async {
      final r = await engine.applyEntries(repo.db, entries, localDeviceId: repo.deviceId, remoteDeviceName: remoteName, clock: repo.clock);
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

  Future<Response> _getBlob(String uuid) async {
    if (!_uuidPattern.hasMatch(uuid)) return _json({'error': 'bad_uuid'}, status: 400);
    final file = repo.blobs.blobFile(uuid);
    if (!file.existsSync()) return _json({'error': 'blob_not_found'}, status: 404);
    final bytes = await file.readAsBytes();
    return Response.ok(bytes, headers: {
      'content-type': 'application/octet-stream',
      'content-length': '${bytes.length}',
    });
  }

  Future<Response> _putBlob(String uuid, Uint8List bytes) async {
    if (!_uuidPattern.hasMatch(uuid)) return _json({'error': 'bad_uuid'}, status: 400);
    if (bytes.length < 21 || bytes[0] != 0x44 || bytes[1] != 0x52 || bytes[2] != 0x42 || bytes[3] != 0x31) {
      return _json({'error': 'bad_blob_format'}, status: 400);
    }
    final dir = repo.blobs.blobsDir;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final target = repo.blobs.blobFile(uuid);
    final tmp = File('${target.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    if (target.existsSync()) await target.delete();
    await tmp.rename(target.path);
    final pending = await repo.db.customSelect(
      'SELECT id FROM attachments WHERE blob_uuid = ? AND local_state = ? AND is_deleted = 0',
      variables: [d.Variable(uuid), d.Variable('missing')],
    ).get();
    if (pending.isNotEmpty) {
      await repo.db.customStatement(
        'UPDATE attachments SET local_state = ? WHERE blob_uuid = ? AND local_state = ? AND is_deleted = 0',
        ['available', uuid, 'missing'],
      );
      repo.notifyExternalChange();
    }
    return _json({'ok': true, 'size': bytes.length});
  }

  // ---------------------------------------------------------------------------
  // WebSocket change notifications
  // ---------------------------------------------------------------------------

  Future<Response> _handleWs(Request request) async {
    final q = request.requestedUri.queryParameters;
    final deviceId = q['device'] ?? '';
    final ts = int.tryParse(q['ts'] ?? '') ?? 0;
    final sig = q['sig'] ?? '';
    final rows = await repo.db.customSelect('SELECT device_id FROM paired_devices WHERE device_id = ? AND is_revoked = 0 LIMIT 1', variables: [d.Variable(deviceId)]).get();
    final ok = rows.isNotEmpty &&
        SyncAuth.isFresh(ts, windowMs: 120000) &&
        SyncAuth.verify(syncKey: syncKey, deviceId: deviceId, tsMs: ts, method: 'GET', path: '/ws', body: const [], signature: sig);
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
    await (repo.db.update(repo.db.pairedDevices)..where((t) => t.deviceId.equals(deviceId))).write(const PairedDevicesCompanion(isRevoked: d.Value(1)));
    SafeLog.info('Paired device revoked', name: 'sync');
  }

  Future<void> unrevokeDevice(String deviceId) async {
    await (repo.db.update(repo.db.pairedDevices)..where((t) => t.deviceId.equals(deviceId))).write(const PairedDevicesCompanion(isRevoked: d.Value(0)));
  }

  Future<void> removeDevice(String deviceId) async {
    await (repo.db.delete(repo.db.pairedDevices)..where((t) => t.deviceId.equals(deviceId))).go();
  }
}
