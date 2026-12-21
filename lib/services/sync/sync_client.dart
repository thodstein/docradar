import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as d;

import '../../core/crypto/crypto_service.dart';
import '../../core/database/app_database.dart';
import '../../core/sync/sync_auth.dart';
import '../../core/sync/sync_merge_engine.dart';
import '../../core/utils/safe_log.dart';
import '../../data/document_repository.dart';

class SyncClientException implements Exception {
  const SyncClientException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Parsed `docradar://pair?h=...&p=...&c=...&k=...&v=...&n=...` QR payload.
class PairingLink {
  const PairingLink({
    required this.host,
    required this.port,
    required this.code,
    required this.publicKeyB64,
    required this.vaultId,
    required this.serverName,
  });

  final String host;
  final int port;
  final String code;
  final String publicKeyB64;
  final String vaultId;
  final String serverName;

  static PairingLink? tryParse(String raw) {
    try {
      final trimmed = raw.trim();
      final uri = Uri.tryParse(trimmed);
      if (uri == null) return null;
      if ((uri.scheme == 'docradar' && uri.host == 'pair') || uri.path.endsWith('/pair')) {
        final q = uri.queryParameters;
        final host = q['h'];
        final port = int.tryParse(q['p'] ?? '');
        final code = q['c'];
        final key = q['k'];
        final vault = q['v'];
        if (host == null || host.isEmpty || port == null || code == null || key == null || vault == null || vault.isEmpty) return null;
        return PairingLink(
          host: host,
          port: port,
          code: code,
          publicKeyB64: key,
          vaultId: vault,
          serverName: q['n'] ?? 'Компьютер',
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String toUriString() => Uri(
        scheme: 'docradar',
        host: 'pair',
        queryParameters: {'h': host, 'p': '$port', 'c': code, 'k': publicKeyB64, 'v': vaultId, 'n': serverName},
      ).toString();
}

class JoinedVault {
  const JoinedVault({
    required this.dek,
    required this.vaultId,
    required this.vaultKcv,
    required this.serverDeviceId,
    required this.serverDeviceName,
    required this.serverPlatform,
    required this.host,
    required this.port,
  });

  final Uint8List dek;
  final String vaultId;
  final String vaultKcv;
  final String serverDeviceId;
  final String serverDeviceName;
  final String serverPlatform;
  final String host;
  final int port;
}

class PairingClient {
  const PairingClient._();

  /// Performs the second half of the X25519 pairing handshake from the joining
  /// device: sends the client public key + one-time code, receives the vault
  /// DEK encrypted to the shared secret, verifies the vault KCV.
  static Future<JoinedVault> join({
    required PairingLink link,
    required String deviceId,
    required String deviceName,
    required String platform,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final kp = await PairCrypto.generateKeyPair();
    final dio = Dio(BaseOptions(
      baseUrl: 'http://${link.host}:${link.port}',
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      validateStatus: (_) => true,
    ));
    Response<dynamic> resp;
    try {
      resp = await dio.post(
        '/api/v1/pair/complete',
        data: jsonEncode({
          'code': link.code,
          'client_pub': kp.publicKeyB64,
          'device_id': deviceId,
          'device_name': deviceName,
          'platform': platform,
        }),
        options: Options(responseType: ResponseType.plain, contentType: 'application/json'),
      );
    } on DioException catch (e) {
      throw SyncClientException('Не удалось связаться с компьютером ${link.host}:${link.port}. Убедитесь, что оба устройства в одной сети Wi-Fi и синхронизация запущена (${e.type.name}).');
    }
    Map<String, dynamic> data;
    try {
      data = (jsonDecode(resp.data.toString()) as Map).cast<String, dynamic>();
    } catch (_) {
      throw SyncClientException('Некорректный ответ сервера сопряжения (HTTP ${resp.statusCode}).');
    }
    if (resp.statusCode != 200 || data['ok'] != true) {
      throw SyncClientException((data['message'] ?? 'Не удалось завершить сопряжение (HTTP ${resp.statusCode}).').toString());
    }
    try {
      final shared = await PairCrypto.sharedKey(seed: kp.seed, remotePublicKeyB64: link.publicKeyB64);
      final aad = utf8.encode('pair|${link.code}|${link.vaultId}');
      final payload = await PairCrypto.decryptJson(
        shared,
        nonceB64: data['nonce_b64'].toString(),
        cipherB64: data['cipher_b64'].toString(),
        macB64: data['mac_b64'].toString(),
        aad: aad,
      );
      if (payload['vault_id'] != link.vaultId) {
        throw const SyncClientException('QR-код относится к другому хранилищу.');
      }
      final dek = base64Decode(payload['dek_b64'].toString());
      final kcv = DefaultCryptoService().computeKcv(dek);
      if (kcv != payload['vault_kcv']) {
        throw const SyncClientException('Проверочный тег хранилища не совпадает. Сопряжение отклонено.');
      }
      return JoinedVault(
        dek: dek,
        vaultId: link.vaultId,
        vaultKcv: kcv,
        serverDeviceId: data['device_id'].toString(),
        serverDeviceName: (data['device_name'] ?? link.serverName).toString(),
        serverPlatform: link.serverName,
        host: link.host,
        port: link.port,
      );
    } on SyncClientException {
      rethrow;
    } catch (_) {
      throw const SyncClientException('Не удалось расшифровать ключ хранилища. Создайте новый QR-код на компьютере.');
    }
  }
}

class SyncProgress {
  const SyncProgress(this.fraction, this.stage);
  final double fraction;
  final String stage;
}

class SyncRunResult {
  const SyncRunResult({
    required this.pushedEntries,
    required this.pulledEntries,
    required this.appliedEntries,
    required this.conflicts,
    required this.blobsUploaded,
    required this.blobsDownloaded,
    required this.blobsFailed,
    required this.finishedAt,
    this.warning,
  });

  final int pushedEntries;
  final int pulledEntries;
  final int appliedEntries;
  final int conflicts;
  final int blobsUploaded;
  final int blobsDownloaded;
  final int blobsFailed;
  final DateTime finishedAt;
  final String? warning;
}

/// Pulls/pushes changelog entries and blob tasks against a paired device.
class SyncClient {
  SyncClient({
    required this.repo,
    required this.syncKey,
    required this.deviceName,
    required this.vaultId,
    required this.vaultKcv,
  });

  final VaultRepository repo;
  final Uint8List syncKey;
  final String deviceName;
  final String vaultId;
  final String vaultKcv;

  Dio _dio(String host, int port) => Dio(BaseOptions(
        baseUrl: 'http://$host:$port',
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 90),
        sendTimeout: const Duration(seconds: 90),
        validateStatus: (_) => true,
      ));

  Future<Response<dynamic>> _signed(Dio dio, String method, String path, {List<int> bodyBytes = const [], Map<String, dynamic>? query}) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final sig = SyncAuth.sign(syncKey: syncKey, deviceId: repo.deviceId, tsMs: ts, method: method, path: path, body: bodyBytes);
    final options = Options(
      headers: {'x-docradar-device': repo.deviceId, 'x-docradar-ts': '$ts', 'x-docradar-sig': sig},
      responseType: ResponseType.bytes,
      validateStatus: (_) => true,
    );
    switch (method) {
      case 'GET':
        return dio.get<dynamic>(path, queryParameters: query, options: options);
      case 'POST':
        return dio.post<dynamic>(path, data: bodyBytes, options: options);
      case 'PUT':
        return dio.put<dynamic>(path, data: bodyBytes, options: options);
    }
    throw ArgumentError.value(method);
  }

  static Map<String, dynamic> _decodeMap(Object? data) {
    final raw = data is List<int> ? utf8.decode(data, allowMalformed: true) : data.toString();
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  }

  static ChangelogEntry _entryFromRow(Map<String, dynamic> row) {
    Object? payload;
    try {
      payload = jsonDecode((row['payload_json'] ?? '{}').toString());
    } catch (_) {
      payload = const <String, dynamic>{};
    }
    return ChangelogEntry(
      hlcTs: row['hlc_ts'].toString(),
      entityType: row['entity_type'].toString(),
      entityId: row['entity_id'].toString(),
      operation: row['operation'].toString(),
      payload: ((payload as Map?) ?? const {}).cast<String, dynamic>(),
      originDeviceId: row['origin_device_id'].toString(),
    );
  }

  String _errorText(Response<dynamic> resp) {
    try {
      final map = _decodeMap(resp.data);
      return (map['message'] ?? map['error'] ?? 'HTTP ${resp.statusCode}').toString();
    } catch (_) {
      return 'HTTP ${resp.statusCode}';
    }
  }

  Future<SyncRunResult> syncWith(PairedDevice device, {void Function(SyncProgress progress)? onProgress}) async {
    final host = device.lastKnownIp;
    final port = device.lastKnownPort;
    if (host == null || host.isEmpty || port == null) {
      throw const SyncClientException('Не указан сетевой адрес устройства. Выполните сопряжение заново.');
    }
    final dio = _dio(host, port);
    var pushed = 0;
    var pulled = 0;
    var applied = 0;
    var conflicts = 0;
    String? warning;

    // 1) Handshake: verify the remote vault is the same vault.
    onProgress?.call(const SyncProgress(0.03, 'Проверка связи с устройством'));
    Response<dynamic> hsResp;
    try {
      hsResp = await dio.get<dynamic>('/api/v1/handshake', options: Options(responseType: ResponseType.bytes, validateStatus: (_) => true));
    } on DioException catch (e) {
      throw SyncClientException('Устройство ${device.deviceName} недоступно по адресу $host:$port (${e.type.name}). Проверьте, что оно включено, в той же сети и синхронизация запущена.');
    }
    if (hsResp.statusCode != 200) {
      throw SyncClientException('Устройство ответило ошибкой: ${_errorText(hsResp)}');
    }
    final hs = _decodeMap(hsResp.data);
    if (hs['vault_kcv'] != vaultKcv) {
      throw const SyncClientException('На устройстве другое хранилище (контрольный тег не совпадает). Сопряжение недействительно — создайте новый QR-код.');
    }

    // 2) Push local-origin entries newer than the push cursor.
    var pushCursor = device.lastPushedHlc ?? '';
    while (true) {
      final rows = await repo.db.customSelect(
        'SELECT * FROM sync_changelog WHERE hlc_ts > ? AND origin_device_id = ? ORDER BY hlc_ts ASC LIMIT 300',
        variables: [d.Variable(pushCursor), d.Variable(repo.deviceId)],
      ).get();
      if (rows.isEmpty) break;
      final entries = rows.map((r) => _entryFromRow(r.data)).toList();
      onProgress?.call(SyncProgress(0.08 + 0.02, 'Отправка изменений: $pushed + ${entries.length}'));
      final bodyBytes = utf8.encode(jsonEncode({'entries': entries.map((e) => e.toJson()).toList(), 'device_name': deviceName}));
      final resp = await _signed(dio, 'POST', '/api/v1/changes', bodyBytes: bodyBytes);
      if (resp.statusCode != 200) {
        throw SyncClientException('Не удалось отправить изменения: ${_errorText(resp)}');
      }
      final res = _decodeMap(resp.data);
      pushed += entries.length;
      conflicts += (res['conflicts_count'] as num?)?.toInt() ?? 0;
      pushCursor = entries.last.hlcTs;
      if (entries.length < 300) break;
    }

    // 3) Pull remote-origin entries newer than the pull cursor and merge them.
    var pullCursor = device.lastPulledHlc ?? '';
    final engine = SyncMergeEngine();
    while (true) {
      onProgress?.call(SyncProgress(0.25 + 0.05, 'Получение изменений: уже получено $pulled'));
      final resp = await _signed(dio, 'GET', '/api/v1/changes', query: {'since': pullCursor, 'limit': '300'});
      if (resp.statusCode != 200) {
        throw SyncClientException('Не удалось получить изменения: ${_errorText(resp)}');
      }
      final res = _decodeMap(resp.data);
      final raw = (res['entries'] as List?) ?? const [];
      final entries = <ChangelogEntry>[];
      for (final e in raw) {
        try {
          entries.add(ChangelogEntry.fromJson((e as Map).cast<String, dynamic>()));
        } catch (_) {}
      }
      if (entries.isNotEmpty) {
        final result = await repo.db.transaction(() => engine.applyEntries(
              repo.db,
              entries,
              localDeviceId: repo.deviceId,
              remoteDeviceName: device.deviceName,
              clock: repo.clock,
            ));
        applied += result.appliedCount;
        conflicts += result.conflictCount;
        pulled += entries.length;
      }
      final ack = (res['ack_hlc'] ?? '').toString();
      if (ack.compareTo(pullCursor) > 0) pullCursor = ack;
      if (entries.isNotEmpty && ack.isEmpty) pullCursor = entries.last.hlcTs;
      if (res['has_more'] != true) break;
    }
    if (pulled > 0) {
      try {
        await repo.db.rebuildFts();
      } catch (_) {}
      repo.notifyExternalChange();
    }

    // 4) Blob queue: upload new local blobs, download missing ones.
    onProgress?.call(const SyncProgress(0.55, 'Синхронизация файлов'));
    final blobResult = await _syncBlobs(dio, device, onProgress: onProgress);
    if (blobResult.failed > 0) {
      warning = 'Не удалось перенести файлов: ${blobResult.failed}. Повторите синхронизацию позже.';
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    await (repo.db.update(repo.db.pairedDevices)..where((t) => t.deviceId.equals(device.deviceId))).write(PairedDevicesCompanion(
      lastPulledHlc: d.Value(pullCursor),
      lastPushedHlc: d.Value(pushCursor),
      lastSyncAt: d.Value(now),
    ));
    onProgress?.call(const SyncProgress(1.0, 'Синхронизация завершена'));
    return SyncRunResult(
      pushedEntries: pushed,
      pulledEntries: pulled,
      appliedEntries: applied,
      conflicts: conflicts,
      blobsUploaded: blobResult.uploaded,
      blobsDownloaded: blobResult.downloaded,
      blobsFailed: blobResult.failed,
      finishedAt: DateTime.fromMillisecondsSinceEpoch(now),
      warning: warning,
    );
  }

  Future<void> _enqueue(String blobUuid, String direction, String deviceId, int totalBytes) async {
    await repo.db.into(repo.db.syncBlobQueues).insert(
          SyncBlobQueuesCompanion.insert(
            blobUuid: blobUuid,
            direction: direction,
            targetDeviceId: d.Value(deviceId),
            totalBytes: totalBytes,
            status: const d.Value('queued'),
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
          mode: d.InsertMode.insertOrIgnore,
        );
  }

  Future<({int uploaded, int downloaded, int failed})> _syncBlobs(
    Dio dio,
    PairedDevice device, {
    void Function(SyncProgress progress)? onProgress,
  }) async {
    final deviceId = device.deviceId;
    final lastSync = device.lastSyncAt ?? 0;
    final atts = await repo.db.select(repo.db.attachments).get();
    final missingLocal = <String>{};
    final availableLocal = <String>{};
    for (final att in atts) {
      if (att.isDeleted != 0) continue;
      final exists = repo.blobs.exists(att.blobUuid);
      if (exists) {
        availableLocal.add(att.blobUuid);
        if (att.localState != 'available') {
          await (repo.db.update(repo.db.attachments)..where((t) => t.id.equals(att.id))).write(const AttachmentsCompanion(localState: d.Value('available')));
        }
        final isNew = lastSync == 0 || att.createdAt > lastSync;
        if (isNew) {
          await _enqueue(att.blobUuid, 'upload', deviceId, att.sizeBytes);
          // Requeue if a previous attempt failed.
          await repo.db.customStatement(
            "UPDATE sync_blob_queue SET status = 'queued', updated_at = ? WHERE blob_uuid = ? AND direction = 'upload' AND target_device_id = ? AND status = 'failed' AND retry_count < 3",
            [DateTime.now().millisecondsSinceEpoch, att.blobUuid, deviceId],
          );
        }
      } else {
        missingLocal.add(att.blobUuid);
        if (att.localState != 'missing') {
          await (repo.db.update(repo.db.attachments)..where((t) => t.id.equals(att.id))).write(const AttachmentsCompanion(localState: d.Value('missing')));
        }
        await _enqueue(att.blobUuid, 'download', deviceId, att.sizeBytes);
      }
    }
    // Remote attachment rows that arrived through the changelog (local_state='missing').
    for (final uuid in missingLocal) {
      await _enqueue(uuid, 'download', deviceId, 0);
    }

    var uploaded = 0;
    var downloaded = 0;
    var failed = 0;

    final uploads = await repo.db.customSelect(
      "SELECT * FROM sync_blob_queue WHERE direction = 'upload' AND target_device_id = ? AND status IN ('queued','failed') AND retry_count < 3 ORDER BY priority ASC, updated_at ASC",
      variables: [d.Variable(deviceId)],
    ).get();
    for (var i = 0; i < uploads.length; i++) {
      final row = uploads[i].data;
      final uuid = row['blob_uuid'].toString();
      onProgress?.call(SyncProgress(0.55 + 0.2 * (i + 1) / uploads.length, 'Отправка файлов: ${i + 1} из ${uploads.length}'));
      if (!repo.blobs.exists(uuid)) {
        await _markBlobTask(uuid, 'upload', deviceId, 'failed', 'Файл отсутствует локально', bumpRetry: true);
        failed++;
        continue;
      }
      try {
        final bytes = await repo.blobs.blobFile(uuid).readAsBytes();
        final resp = await _signed(dio, 'PUT', '/api/v1/blobs/$uuid', bodyBytes: bytes);
        if (resp.statusCode == 200) {
          await _markBlobTask(uuid, 'upload', deviceId, 'done', null);
          uploaded++;
        } else {
          await _markBlobTask(uuid, 'upload', deviceId, 'failed', _errorText(resp), bumpRetry: true);
          failed++;
        }
      } catch (e) {
        await _markBlobTask(uuid, 'upload', deviceId, 'failed', e.runtimeType.toString(), bumpRetry: true);
        failed++;
      }
    }

    final downloads = await repo.db.customSelect(
      "SELECT * FROM sync_blob_queue WHERE direction = 'download' AND target_device_id = ? AND status IN ('queued','failed') AND retry_count < 3 ORDER BY priority ASC, updated_at ASC",
      variables: [d.Variable(deviceId)],
    ).get();
    final dir = repo.blobs.blobsDir;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    for (var i = 0; i < downloads.length; i++) {
      final row = downloads[i].data;
      final uuid = row['blob_uuid'].toString();
      onProgress?.call(SyncProgress(0.75 + 0.24 * (i + 1) / downloads.length, 'Получение файлов: ${i + 1} из ${downloads.length}'));
      if (repo.blobs.exists(uuid)) {
        await _markBlobTask(uuid, 'download', deviceId, 'done', null);
        await _markAttachmentAvailable(uuid);
        downloaded++;
        continue;
      }
      try {
        final resp = await _signed(dio, 'GET', '/api/v1/blobs/$uuid');
        if (resp.statusCode == 200 && resp.data is List<int>) {
          final bytes = Uint8List.fromList(resp.data as List<int>);
          final target = repo.blobs.blobFile(uuid);
          final tmp = File('${target.path}.part');
          await tmp.writeAsBytes(bytes, flush: true);
          if (target.existsSync()) await target.delete();
          await tmp.rename(target.path);
          await _markBlobTask(uuid, 'download', deviceId, 'done', null);
          await _markAttachmentAvailable(uuid);
          downloaded++;
        } else if (resp.statusCode == 404) {
          await _markBlobTask(uuid, 'download', deviceId, 'missing_remote', 'Файл ещё не доставлен на устройство', bumpRetry: true);
          failed++;
        } else {
          await _markBlobTask(uuid, 'download', deviceId, 'failed', _errorText(resp), bumpRetry: true);
          failed++;
        }
      } catch (e) {
        await _markBlobTask(uuid, 'download', deviceId, 'failed', e.runtimeType.toString(), bumpRetry: true);
        failed++;
      }
    }
    if (uploaded + downloaded > 0) {
      try {
        await repo.db.rebuildFts();
      } catch (_) {}
      repo.notifyExternalChange();
    }
    return (uploaded: uploaded, downloaded: downloaded, failed: failed);
  }

  Future<void> _markBlobTask(String uuid, String direction, String deviceId, String status, String? error, {bool bumpRetry = false}) async {
    await repo.db.customStatement(
      'UPDATE sync_blob_queue SET status = ?, last_error = ?, retry_count = retry_count + ?, updated_at = ? WHERE blob_uuid = ? AND direction = ? AND target_device_id = ?',
      [status, error, bumpRetry ? 1 : 0, DateTime.now().millisecondsSinceEpoch, uuid, direction, deviceId],
    );
  }

  Future<void> _markAttachmentAvailable(String blobUuid) async {
    await repo.db.customStatement(
      "UPDATE attachments SET local_state = 'available' WHERE blob_uuid = ? AND local_state = 'missing'",
      [blobUuid],
    );
  }

  /// Counts queued/failed blob tasks for a device (shown in the sync UI).
  Future<({int pending, int failed})> blobQueueStats(String deviceId) async {
    final pending = await repo.db.customSelect(
      "SELECT COUNT(*) AS c FROM sync_blob_queue WHERE target_device_id = ? AND status IN ('queued','failed')",
      variables: [d.Variable(deviceId)],
    ).getSingle();
    final failed = await repo.db.customSelect(
      "SELECT COUNT(*) AS c FROM sync_blob_queue WHERE target_device_id = ? AND status = 'failed'",
      variables: [d.Variable(deviceId)],
    ).getSingle();
    return (pending: (pending.data['c'] as num?)?.toInt() ?? 0, failed: (failed.data['c'] as num?)?.toInt() ?? 0);
  }
}

/// Persistent WebSocket subscription to the host's change notifications.
class SyncLiveConnection {
  WebSocket? _socket;
  Timer? _debounce;
  bool _closed = false;

  bool get isConnected => _socket != null;

  Future<void> connect({
    required String host,
    required int port,
    required String deviceId,
    required List<int> syncKey,
    required Future<void> Function() onChanged,
    void Function(bool connected)? onState,
  }) async {
    await close();
    _closed = false;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final sig = SyncAuth.sign(syncKey: syncKey, deviceId: deviceId, tsMs: ts, method: 'GET', path: '/ws', body: const []);
    try {
      final uri = Uri(scheme: 'ws', host: host, port: port, path: '/ws', queryParameters: {'device': deviceId, 'ts': '$ts', 'sig': sig});
      final socket = await WebSocket.connect(uri.toString()).timeout(const Duration(seconds: 8));
      if (_closed) {
        await socket.close();
        return;
      }
      _socket = socket;
      onState?.call(true);
      socket.listen(
        (message) {
          try {
            final data = jsonDecode(message.toString());
            if (data is Map && data['type'] == 'changed') {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 600), () {
                onChanged();
              });
            }
          } catch (_) {}
        },
        onDone: () {
          _socket = null;
          onState?.call(false);
        },
        onError: (_) {
          _socket = null;
          onState?.call(false);
        },
        cancelOnError: true,
      );
    } catch (e) {
      SafeLog.warn('Live sync socket failed: ${e.runtimeType}', name: 'sync');
      onState?.call(false);
    }
  }

  Future<void> close() async {
    _closed = true;
    _debounce?.cancel();
    final s = _socket;
    _socket = null;
    if (s != null) {
      try {
        await s.close();
      } catch (_) {}
    }
  }
}
