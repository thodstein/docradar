import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as d;

import '../../core/crypto/crypto_service.dart';
import '../../core/calendar/traffic_light_evaluator.dart' show TrafficStatus;
import '../../core/database/app_database.dart';
import '../../core/sync/sync_auth.dart';
import '../../core/sync/sync_merge_engine.dart';
import '../../core/sync/sync_tls.dart';
import '../../core/utils/safe_log.dart';
import '../../data/document_repository.dart';

class SyncClientException implements Exception {
  const SyncClientException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Parsed pairing QR payload: either the JSON object from spec 9.2
/// (`{v, vault_id, ips, port, cert_sha256, token, ...}`) or the legacy
/// `docradar://pair?h=...&p=...&c=...&k=...&v=...&n=...` URI.
class PairingLink {
  const PairingLink({
    required this.host,
    required this.port,
    required this.code,
    required this.publicKeyB64,
    required this.vaultId,
    required this.serverName,
    this.token = '',
    this.certSha256 = '',
    this.macAddress = '',
  });

  final String host;
  final int port;
  final String code;
  final String publicKeyB64;
  final String vaultId;
  final String serverName;

  /// 256-bit one-time token from the JSON QR payload (empty for legacy URIs).
  final String token;

  /// `cert_sha256` fingerprint advertised in the JSON payload (empty if absent).
  final String certSha256;

  /// Host LAN MAC address for Wake-on-LAN (empty when not advertised).
  final String macAddress;

  static PairingLink? tryParse(String raw) {
    try {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      if (trimmed.startsWith('{')) {
        final map = (jsonDecode(trimmed) as Map).cast<String, dynamic>();
        final vault = (map['vault_id'] ?? '').toString();
        final portRaw = map['port'];
        final port = portRaw is int ? portRaw : int.tryParse('$portRaw');
        final token = (map['token'] ?? '').toString();
        final code = (map['code'] ?? '').toString();
        final key = (map['k'] ?? '').toString();
        final ipsRaw = map['ips'];
        final ips = ipsRaw is List
            ? ipsRaw
                  .map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList()
            : const <String>[];
        final host = ips.isNotEmpty
            ? ips.first
            : (map['host'] ?? '').toString();
        if (host.isEmpty ||
            port == null ||
            port <= 0 ||
            vault.isEmpty ||
            key.isEmpty ||
            token.isEmpty ||
            code.isEmpty)
          return null;
        return PairingLink(
          host: host,
          port: port,
          code: code,
          publicKeyB64: key,
          vaultId: vault,
          serverName: (map['n'] ?? 'Компьютер').toString(),
          token: token,
          certSha256: (map['cert_sha256'] ?? '').toString(),
          macAddress: (map['mac'] ?? '').toString(),
        );
      }
      final uri = Uri.tryParse(trimmed);
      if (uri == null) return null;
      if ((uri.scheme == 'docradar' && uri.host == 'pair') ||
          uri.path.endsWith('/pair')) {
        final q = uri.queryParameters;
        final host = q['h'];
        final port = int.tryParse(q['p'] ?? '');
        final code = q['c'];
        final key = q['k'];
        final vault = q['v'];
        if (host == null ||
            host.isEmpty ||
            port == null ||
            code == null ||
            key == null ||
            vault == null ||
            vault.isEmpty)
          return null;
        return PairingLink(
          host: host,
          port: port,
          code: code,
          publicKeyB64: key,
          vaultId: vault,
          serverName: q['n'] ?? 'Компьютер',
          token: q['t'] ?? '',
          certSha256: q['f'] ?? '',
          macAddress: q['m'] ?? '',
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
    queryParameters: {
      'h': host,
      'p': '$port',
      'c': code,
      'k': publicKeyB64,
      'v': vaultId,
      'n': serverName,
      if (token.isNotEmpty) 't': token,
      if (certSha256.isNotEmpty) 'f': certSha256,
      if (macAddress.isNotEmpty) 'm': macAddress,
    },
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
    this.serverMacAddress = '',
    this.serverCertSha256 = '',
  });

  final Uint8List dek;
  final String vaultId;
  final String vaultKcv;
  final String serverDeviceId;
  final String serverDeviceName;
  final String serverPlatform;
  final String host;
  final int port;
  final String serverMacAddress;

  /// Actual TLS certificate fingerprint observed during pairing (used to pin
  /// legacy QR links that carried no `cert_sha256`).
  final String serverCertSha256;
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
    // HTTPS with strict certificate pinning from the QR payload's cert_sha256.
    // Legacy URIs carry no fingerprint; the X25519 secret in the QR still
    // protects the vault key exchange, so first use is allowed only there and
    // the observed certificate fingerprint is recorded for subsequent pins.
    String observedCertSha = '';
    final dio = createPinnedDio(
      host: link.host,
      port: link.port,
      pinnedSha256Hex: link.certSha256,
      allowUnpinned: link.certSha256.isEmpty,
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      onPeerCertificate: (der) {
        if (observedCertSha.isEmpty) {
          observedCertSha = SyncAuth.sha256Hex(der);
        }
      },
    );
    Response<dynamic> resp;
    try {
      resp = await dio.post(
        '/api/v1/pair/complete',
        data: jsonEncode({
          'code': link.code,
          if (link.token.isNotEmpty) 'pairing_token': link.token,
          'client_pub': kp.publicKeyB64,
          'device_id': deviceId,
          'device_name': deviceName,
          'platform': platform,
        }),
        options: Options(
          responseType: ResponseType.plain,
          contentType: 'application/json',
        ),
      );
    } on DioException catch (e) {
      if (isCertificateRejection(e)) {
        throw const SyncClientException(
          'Сертификат компьютера не совпадает с QR-кодом. Соединение отклонено (возможна атака «человек посередине»). Создайте новый QR-код на компьютере.',
        );
      }
      throw SyncClientException(
        'Не удалось связаться с компьютером ${link.host}:${link.port}. Убедитесь, что оба устройства в одной сети Wi-Fi и синхронизация запущена (${e.type.name}).',
      );
    }
    Map<String, dynamic> data;
    try {
      data = (jsonDecode(resp.data.toString()) as Map).cast<String, dynamic>();
    } catch (_) {
      throw SyncClientException(
        'Некорректный ответ сервера сопряжения (HTTP ${resp.statusCode}).',
      );
    }
    if (resp.statusCode != 200 || data['ok'] != true) {
      throw SyncClientException(
        (data['message'] ??
                'Не удалось завершить сопряжение (HTTP ${resp.statusCode}).')
            .toString(),
      );
    }
    try {
      final shared = await PairCrypto.sharedKey(
        seed: kp.seed,
        remotePublicKeyB64: link.publicKeyB64,
      );
      final aad = utf8.encode('pair|${link.code}|${link.vaultId}');
      final payload = await PairCrypto.decryptJson(
        shared,
        nonceB64: data['nonce_b64'].toString(),
        cipherB64: data['cipher_b64'].toString(),
        macB64: data['mac_b64'].toString(),
        aad: aad,
      );
      if (payload['vault_id'] != link.vaultId) {
        throw const SyncClientException(
          'QR-код относится к другому хранилищу.',
        );
      }
      final dek = base64Decode(payload['dek_b64'].toString());
      final kcv = DefaultCryptoService().computeKcv(dek);
      if (kcv != payload['vault_kcv']) {
        throw const SyncClientException(
          'Проверочный тег хранилища не совпадает. Сопряжение отклонено.',
        );
      }
      return JoinedVault(
        dek: dek,
        vaultId: link.vaultId,
        vaultKcv: kcv,
        serverDeviceId: data['device_id'].toString(),
        serverDeviceName: (data['device_name'] ?? link.serverName).toString(),
        serverPlatform: (data['platform'] ?? link.serverName).toString(),
        host: link.host,
        port: link.port,
        serverMacAddress: link.macAddress,
        serverCertSha256: link.certSha256.isNotEmpty
            ? link.certSha256.toLowerCase()
            : observedCertSha,
      );
    } on SyncClientException {
      rethrow;
    } catch (_) {
      throw const SyncClientException(
        'Не удалось расшифровать ключ хранилища. Создайте новый QR-код на компьютере.',
      );
    }
  }
}

class SyncProgress {
  const SyncProgress(this.fraction, this.stage);
  final double fraction;
  final String stage;
}

/// Whether [device] is confirmed as the desktop main vault (only such acks
/// may set `synced_to_primary = 1` and unlock mobile auto-offload).
bool isPrimaryVaultPeer(PairedDevice device) {
  if (device.deviceRole != 'primary_vault') return false;
  final platform = device.platform.toLowerCase();
  return !(platform.contains('android') || platform.contains('ios'));
}

/// Blob UUIDs of "hot" documents under the hybrid download policy (spec 9.3):
/// overdue / critical / warning / in-progress documents and any document that
/// still has open action items. Returns `null` when the view pass fails so
/// callers can fall back to downloading everything.
Future<Set<String>?> hotDocumentBlobUuids(VaultRepository repo) async {
  try {
    final out = <String>{};
    final views = await repo.loadAllViews();
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      final hot =
          v.status == TrafficStatus.overdue ||
          v.status == TrafficStatus.critical ||
          v.status == TrafficStatus.warning ||
          v.status == TrafficStatus.inProgress ||
          v.actionItems.any((a) => a.status != 'done');
      if (!hot) continue;
      for (final a in v.attachments) {
        out.add(a.blobUuid);
      }
    }
    return out;
  } catch (_) {
    return null;
  }
}

/// Decides whether a missing blob should be downloaded automatically under
/// [downloadPolicy]: `full` (all), `on_demand` (none) or `hybrid` (hot docs).
Future<bool Function(String blobUuid)> downloadPolicyFilter(
  VaultRepository repo,
  String policy,
) async {
  if (policy == 'on_demand') return (_) => false;
  if (policy == 'hybrid') {
    final hot = await hotDocumentBlobUuids(repo);
    if (hot != null) return (uuid) => hot.contains(uuid);
  }
  return (_) => true;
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
    this.isPaused,
  });

  final VaultRepository repo;
  final Uint8List syncKey;
  final String deviceName;
  final String vaultId;
  final String vaultKcv;

  /// Optional cooperative pause (e.g. while a priority-0 on-demand
  /// original transfer is in flight). Checked between chunks and files.
  final bool Function()? isPaused;

  Future<void> _waitIfPaused() async {
    final cb = isPaused;
    if (cb == null) return;
    while (cb()) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  Dio _dio(String host, int port, String pinnedCertSha256) => createPinnedDio(
    host: host,
    port: port,
    pinnedSha256Hex: pinnedCertSha256,
  );

  static String _requirePin(PairedDevice device) {
    final pin = device.certFingerprintSha256.trim();
    if (pin.isEmpty) {
      throw const SyncClientException(
        'Сертификат устройства не закреплён. Выполните сопряжение заново по новому QR-коду.',
      );
    }
    return pin;
  }

  Future<Response<dynamic>> _signed(
    Dio dio,
    String method,
    String path, {
    List<int> bodyBytes = const [],
    Map<String, dynamic>? query,
    Map<String, String> headers = const {},
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final sig = SyncAuth.sign(
      syncKey: syncKey,
      deviceId: repo.deviceId,
      tsMs: ts,
      method: method,
      path: path,
      body: bodyBytes,
    );
    final options = Options(
      headers: {
        'x-docradar-device': repo.deviceId,
        'x-docradar-ts': '$ts',
        'x-docradar-sig': sig,
        ...headers,
      },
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
    final raw = data is List<int>
        ? utf8.decode(data, allowMalformed: true)
        : data.toString();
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
      return (map['message'] ?? map['error'] ?? 'HTTP ${resp.statusCode}')
          .toString();
    } catch (_) {
      return 'HTTP ${resp.statusCode}';
    }
  }

  Future<SyncRunResult> syncWith(
    PairedDevice device, {
    void Function(SyncProgress progress)? onProgress,
    String downloadPolicy = 'hybrid',
  }) async {
    final host = device.lastKnownIp;
    final port = device.lastKnownPort;
    if (host == null || host.isEmpty || port == null) {
      throw const SyncClientException(
        'Не указан сетевой адрес устройства. Выполните сопряжение заново.',
      );
    }
    final dio = _dio(host, port, _requirePin(device));
    var pushed = 0;
    var pulled = 0;
    var applied = 0;
    var conflicts = 0;
    String? warning;

    // 1) Handshake: verify the remote vault is the same vault.
    onProgress?.call(const SyncProgress(0.03, 'Проверка связи с устройством'));
    Response<dynamic> hsResp;
    try {
      hsResp = await dio.get<dynamic>(
        '/api/v1/handshake',
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (e) {
      if (isCertificateRejection(e)) {
        throw const SyncClientException(
          'Сертификат устройства не совпадает с закреплённым отпечатком. Синхронизация остановлена (возможна подмена устройства в сети).',
        );
      }
      throw SyncClientException(
        'Устройство ${device.deviceName} недоступно по адресу $host:$port (${e.type.name}). Проверьте, что оно включено, в той же сети и синхронизация запущена.',
      );
    }
    if (hsResp.statusCode != 200) {
      throw SyncClientException(
        'Устройство ответило ошибкой: ${_errorText(hsResp)}',
      );
    }
    final hs = _decodeMap(hsResp.data);
    if (hs['vault_kcv'] != vaultKcv) {
      throw const SyncClientException(
        'На устройстве другое хранилище (контрольный тег не совпадает). Сопряжение недействительно — создайте новый QR-код.',
      );
    }

    // 2) Push local-origin entries newer than the push cursor.
    var pushCursor = device.lastPushedHlc ?? '';
    while (true) {
      await _waitIfPaused();
      final rows = await repo.db
          .customSelect(
            'SELECT * FROM sync_changelog WHERE hlc_ts > ? AND origin_device_id = ? ORDER BY hlc_ts ASC LIMIT 300',
            variables: [d.Variable(pushCursor), d.Variable(repo.deviceId)],
          )
          .get();
      if (rows.isEmpty) break;
      final entries = rows.map((r) => _entryFromRow(r.data)).toList();
      onProgress?.call(
        SyncProgress(
          0.08 + 0.02,
          'Отправка изменений: $pushed + ${entries.length}',
        ),
      );
      final bodyBytes = utf8.encode(
        jsonEncode({
          'entries': entries.map((e) => e.toJson()).toList(),
          'device_name': deviceName,
        }),
      );
      final resp = await _signed(
        dio,
        'POST',
        '/api/v1/changes',
        bodyBytes: bodyBytes,
      );
      if (resp.statusCode != 200) {
        throw SyncClientException(
          'Не удалось отправить изменения: ${_errorText(resp)}',
        );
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
      await _waitIfPaused();
      onProgress?.call(
        SyncProgress(0.25 + 0.05, 'Получение изменений: уже получено $pulled'),
      );
      final resp = await _signed(
        dio,
        'GET',
        '/api/v1/changes',
        query: {'since': pullCursor, 'limit': '300'},
      );
      if (resp.statusCode != 200) {
        throw SyncClientException(
          'Не удалось получить изменения: ${_errorText(resp)}',
        );
      }
      final res = _decodeMap(resp.data);
      final raw = (res['entries'] as List?) ?? const [];
      final entries = <ChangelogEntry>[];
      for (final e in raw) {
        try {
          entries.add(
            ChangelogEntry.fromJson((e as Map).cast<String, dynamic>()),
          );
        } catch (_) {}
      }
      if (entries.isNotEmpty) {
        final result = await repo.db.transaction(
          () => engine.applyEntries(
            repo.db,
            entries,
            localDeviceId: repo.deviceId,
            remoteDeviceName: device.deviceName,
            clock: repo.clock,
          ),
        );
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
    await _waitIfPaused();
    onProgress?.call(const SyncProgress(0.55, 'Синхронизация файлов'));
    final blobResult = await _syncBlobs(
      dio,
      device,
      onProgress: onProgress,
      downloadPolicy: downloadPolicy,
    );
    if (blobResult.failed > 0) {
      warning =
          'Не удалось перенести файлов: ${blobResult.failed}. Повторите синхронизацию позже.';
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    await (repo.db.update(
      repo.db.pairedDevices,
    )..where((t) => t.deviceId.equals(device.deviceId))).write(
      PairedDevicesCompanion(
        lastPulledHlc: d.Value(pullCursor),
        lastPushedHlc: d.Value(pushCursor),
        lastSyncAt: d.Value(now),
      ),
    );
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

  Future<void> _enqueue(
    String blobUuid,
    String direction,
    String deviceId,
    int totalBytes,
  ) async {
    await repo.db
        .into(repo.db.syncBlobQueues)
        .insert(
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
    String downloadPolicy = 'hybrid',
  }) async {
    final deviceId = device.deviceId;
    // Only the primary desktop vault confirms that a scan reached the main
    // vault; acks from other Android clients or shared folders must not unlock
    // auto-offload/eviction.
    final ackFromPrimary = isPrimaryVaultPeer(device);
    final lastSync = device.lastSyncAt ?? 0;
    final atts = await repo.db.select(repo.db.attachments).get();
    final missingLocal = <String>{};
    final availableLocal = <String>{};
    // Blobs previously downloaded from a peer (e.g. thumbnails) must not be
    // queued back for upload on every subsequent sync.
    final downloadedBlobs =
        (await repo.db
                .customSelect(
                  "SELECT blob_uuid FROM sync_blob_queue WHERE direction = 'download' AND status IN ('done', 'in_progress')",
                )
                .get())
            .map((r) => r.data['blob_uuid'].toString())
            .toSet();
    // Which missing blobs should be pulled automatically under the current
    // download policy (section 9.3):
    //  * full      — every missing blob;
    //  * on_demand — none (loaded when the user opens the document);
    //  * hybrid    — only attachments of hot documents (overdue/critical/
    //                warning/in-progress or with open action items); green and
    //                archived ones stay remote-only until opened.
    final allowDownload = await downloadPolicyFilter(repo, downloadPolicy);
    for (final att in atts) {
      if (att.isDeleted != 0) continue;
      final exists = repo.blobs.exists(att.blobUuid);
      if (exists) {
        availableLocal.add(att.blobUuid);
        if (att.localState != 'available' || att.isCachedLocally != 1) {
          await (repo.db.update(
            repo.db.attachments,
          )..where((t) => t.id.equals(att.id))).write(
            const AttachmentsCompanion(
              localState: d.Value('available'),
              isCachedLocally: d.Value(1),
            ),
          );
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
        if (att.localState != 'missing' || att.isCachedLocally != 0) {
          await (repo.db.update(
            repo.db.attachments,
          )..where((t) => t.id.equals(att.id))).write(
            const AttachmentsCompanion(
              localState: d.Value('missing'),
              isCachedLocally: d.Value(0),
            ),
          );
        }
        if (allowDownload(att.blobUuid)) {
          await _enqueue(att.blobUuid, 'download', deviceId, att.sizeBytes);
        }
      }
      // Thumbnails (<= 30 KB WebP) are always pulled so an on-demand client
      // has previews even when the original blob stays remote-only. New/thumbs
      // present locally are queued for upload; `insertOrIgnore` keeps done
      // queue rows from being re-sent.
      final thumb = (att.thumbBlobUuid ?? '').trim();
      if (repo.blobs.isValidBlobId(thumb)) {
        if (repo.blobs.exists(thumb)) {
          if (!downloadedBlobs.contains(thumb)) {
            await _enqueue(thumb, 'upload', deviceId, 0);
          }
        } else {
          await _enqueue(thumb, 'download', deviceId, 0);
        }
      }
    }
    // Remote attachment rows that arrived through the changelog (local_state='missing').
    for (final uuid in missingLocal) {
      if (allowDownload(uuid)) await _enqueue(uuid, 'download', deviceId, 0);
    }

    var uploaded = 0;
    var downloaded = 0;
    var failed = 0;

    final uploads = await repo.db
        .customSelect(
          "SELECT * FROM sync_blob_queue WHERE direction = 'upload' AND target_device_id = ? AND status IN ('queued','failed') AND retry_count < 3 ORDER BY priority ASC, updated_at ASC",
          variables: [d.Variable(deviceId)],
        )
        .get();
    for (var i = 0; i < uploads.length; i++) {
      await _waitIfPaused();
      final row = uploads[i].data;
      final uuid = row['blob_uuid'].toString();
      onProgress?.call(
        SyncProgress(
          0.55 + 0.2 * (i + 1) / uploads.length,
          'Отправка файлов: ${i + 1} из ${uploads.length}',
        ),
      );
      if (!repo.blobs.exists(uuid)) {
        await _markBlobTask(
          uuid,
          'upload',
          deviceId,
          'failed',
          'Файл отсутствует локально',
          bumpRetry: true,
        );
        failed++;
        continue;
      }
      try {
        final bytes = await repo.blobs.blobFile(uuid).readAsBytes();
        final digest = sha256.convert(bytes).toString();
        // Chunked upload (1 MB per PUT with Content-Range, spec 9.3). The
        // server accumulates chunks in `<uuid>.enc.part`, verifies SHA-256 on
        // the final chunk and atomically promotes the blob.
        final chunkSize = 1024 * 1024;
        var offset = 0;
        var resetAttempts = 0;
        while (offset < bytes.length) {
          await _waitIfPaused();
          final end =
              (offset + chunkSize < bytes.length
                  ? offset + chunkSize
                  : bytes.length) -
              1;
          final chunk = Uint8List.sublistView(bytes, offset, end + 1);
          final resp = await _signed(
            dio,
            'PUT',
            '/api/v1/blobs/$uuid',
            bodyBytes: chunk,
            headers: {
              'content-range': 'bytes $offset-$end/${bytes.length}',
              'x-content-sha256': digest,
            },
          );
          if (resp.statusCode == 200) {
            final res = _decodeMap(resp.data);
            final state = (res['status'] ?? '').toString();
            if (state == 'partial') {
              final received =
                  (res['received_bytes'] as num?)?.toInt() ?? (end + 1);
              if (received <= offset) {
                throw SyncClientException('Сервер не подтвердил приём файла.');
              }
              offset = received;
              continue;
            }
            offset = bytes.length;
            break;
          }
          if (resp.statusCode == 409) {
            // Server has a partial file at a different offset: resume from its
            // acknowledged position (or restart from zero once).
            final res = _decodeMap(resp.data);
            final received = (res['received_bytes'] as num?)?.toInt() ?? 0;
            resetAttempts++;
            if (resetAttempts > 2) {
              throw SyncClientException(
                'Не удалось согласовать докачку файла.',
              );
            }
            offset = (received >= 0 && received < bytes.length) ? received : 0;
            if (received > bytes.length) offset = 0;
            continue;
          }
          throw SyncClientException(_errorText(resp));
        }
        await _markBlobTask(uuid, 'upload', deviceId, 'done', null);
        // Primary acknowledged the uploaded blob: safe for LRU/offload.
        if (ackFromPrimary) {
          await repo.db.customStatement(
            'UPDATE attachments SET synced_to_primary = 1, last_accessed_at = ? WHERE blob_uuid = ?',
            [DateTime.now().millisecondsSinceEpoch, uuid],
          );
        }
        uploaded++;
      } catch (e) {
        await _markBlobTask(
          uuid,
          'upload',
          deviceId,
          'failed',
          e is SyncClientException ? e.message : e.runtimeType.toString(),
          bumpRetry: true,
        );
        failed++;
      }
    }

    final dl = await _downloadQueued(
      dio,
      deviceId,
      fromPrimary: ackFromPrimary,
      onProgress: (fraction, stage) =>
          onProgress?.call(SyncProgress(0.75 + 0.24 * fraction, stage)),
    );
    downloaded += dl.downloaded;
    failed += dl.failed;
    if (uploaded + downloaded > 0) {
      try {
        await repo.db.rebuildFts();
      } catch (_) {}
      repo.notifyExternalChange();
    }
    return (uploaded: uploaded, downloaded: downloaded, failed: failed);
  }

  Future<({int downloaded, int failed})> _downloadQueued(
    Dio dio,
    String deviceId, {
    String? onlyUuid,
    bool fromPrimary = false,
    void Function(double fraction, String stage)? onProgress,
  }) async {
    final downloads = await repo.db
        .customSelect(
          onlyUuid == null
              ? "SELECT * FROM sync_blob_queue WHERE direction = 'download' AND target_device_id = ? AND status IN ('queued','failed') AND retry_count < 3 ORDER BY priority ASC, updated_at ASC"
              : "SELECT * FROM sync_blob_queue WHERE direction = 'download' AND target_device_id = ? AND blob_uuid = ? AND status IN ('queued','failed') ORDER BY priority ASC, updated_at ASC",
          variables: [
            d.Variable(deviceId),
            if (onlyUuid != null) d.Variable(onlyUuid),
          ],
        )
        .get();
    final dir = repo.blobs.blobsDir;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    var downloaded = 0;
    var failed = 0;
    for (var i = 0; i < downloads.length; i++) {
      await _waitIfPaused();
      final row = downloads[i].data;
      final uuid = row['blob_uuid'].toString();
      onProgress?.call(
        (i + 1) / downloads.length,
        'Получение файлов: ${i + 1} из ${downloads.length}',
      );
      if (repo.blobs.exists(uuid)) {
        await _markBlobTask(uuid, 'download', deviceId, 'done', null);
        await _markAttachmentAvailable(uuid, fromPrimary: fromPrimary);
        downloaded++;
        continue;
      }
      try {
        final target = repo.blobs.blobFile(uuid);
        final part = File('${target.path}.part');
        var offset = 0;
        if (part.existsSync()) {
          try {
            offset = await part.length();
          } catch (_) {
            offset = 0;
          }
        }
        // Resume an interrupted download from the bytes already on disk.
        final resp = await _signed(
          dio,
          'GET',
          '/api/v1/blobs/$uuid',
          headers: offset > 0 ? {'Range': 'bytes=$offset-'} : const {},
        );
        final data = resp.data is List<int>
            ? Uint8List.fromList(resp.data as List<int>)
            : null;
        final status = resp.statusCode ?? 0;
        if (status == 404) {
          await _markBlobTask(
            uuid,
            'download',
            deviceId,
            'missing_remote',
            'Файл ещё не доставлен на устройство',
            bumpRetry: true,
          );
          failed++;
          continue;
        }
        if (status == 416) {
          // Stale partial file: drop it and let the next sync restart cleanly.
          if (part.existsSync()) await part.delete();
          await _markBlobTask(
            uuid,
            'download',
            deviceId,
            'failed',
            'Повторная докачка',
            bumpRetry: true,
          );
          failed++;
          continue;
        }
        if (data == null || (status != 200 && status != 206)) {
          await _markBlobTask(
            uuid,
            'download',
            deviceId,
            'failed',
            _errorText(resp),
            bumpRetry: true,
          );
          failed++;
          continue;
        }
        if (status == 206 && offset > 0) {
          await part.writeAsBytes(data, mode: FileMode.append, flush: true);
        } else {
          // Full body (first attempt, or the server ignored Range).
          offset = 0;
          await part.writeAsBytes(data, flush: true);
        }
        final assembled = await part.readAsBytes();
        final totalHeader = resp.headers.value('content-range');
        int? expectedTotal;
        if (totalHeader != null) {
          expectedTotal = int.tryParse(totalHeader.split('/').last.trim());
        } else if (status == 200) {
          expectedTotal =
              int.tryParse(resp.headers.value('content-length') ?? '') ??
              data.length;
        }
        final expectedSha = resp.headers.value('x-content-sha256');
        final magicOk =
            assembled.length >= 21 &&
            assembled[0] == 0x44 &&
            assembled[1] == 0x52 &&
            assembled[2] == 0x42 &&
            assembled[3] == 0x31;
        final lengthOk =
            expectedTotal == null || assembled.length == expectedTotal;
        final hashOk =
            expectedSha == null ||
            expectedSha.isEmpty ||
            sha256.convert(assembled).toString() == expectedSha;
        if (!magicOk || !lengthOk || !hashOk) {
          if (part.existsSync()) await part.delete();
          await _markBlobTask(
            uuid,
            'download',
            deviceId,
            'failed',
            'Проверка SHA-256 не пройдена — докачка с начала',
            bumpRetry: true,
          );
          failed++;
          continue;
        }
        if (target.existsSync()) await target.delete();
        await part.rename(target.path);
        await _markBlobTask(uuid, 'download', deviceId, 'done', null);
        await _markAttachmentAvailable(uuid, fromPrimary: fromPrimary);
        downloaded++;
      } catch (e) {
        // Keep `.part` so the next sync resumes from where it stopped.
        await _markBlobTask(
          uuid,
          'download',
          deviceId,
          'failed',
          e.runtimeType.toString(),
          bumpRetry: true,
        );
        failed++;
      }
    }
    return (downloaded: downloaded, failed: failed);
  }

  Future<void> _markBlobTask(
    String uuid,
    String direction,
    String deviceId,
    String status,
    String? error, {
    bool bumpRetry = false,
  }) async {
    await repo.db.customStatement(
      'UPDATE sync_blob_queue SET status = ?, last_error = ?, retry_count = retry_count + ?, updated_at = ? WHERE blob_uuid = ? AND direction = ? AND target_device_id = ?',
      [
        status,
        error,
        bumpRetry ? 1 : 0,
        DateTime.now().millisecondsSinceEpoch,
        uuid,
        direction,
        deviceId,
      ],
    );
  }

  Future<void> _markAttachmentAvailable(
    String blobUuid, {
    required bool fromPrimary,
  }) async {
    if (fromPrimary) {
      await repo.db.customStatement(
        "UPDATE attachments SET local_state = 'available', is_cached_locally = 1, synced_to_primary = 1, last_accessed_at = ? WHERE blob_uuid = ? AND local_state = 'missing'",
        [DateTime.now().millisecondsSinceEpoch, blobUuid],
      );
    } else {
      await repo.db.customStatement(
        "UPDATE attachments SET local_state = 'available', is_cached_locally = 1, last_accessed_at = ? WHERE blob_uuid = ? AND local_state = 'missing'",
        [DateTime.now().millisecondsSinceEpoch, blobUuid],
      );
    }
  }

  /// Downloads one encrypted blob from [device] on demand (used when the
  /// user opens a remote-only attachment under the on-demand/hybrid policy).
  Future<bool> downloadSingleBlob(
    PairedDevice device,
    String blobUuid, {
    void Function(SyncProgress progress)? onProgress,
  }) async {
    final host = device.lastKnownIp;
    final port = device.lastKnownPort;
    if (host == null || host.isEmpty || port == null) return false;
    final dio = _dio(host, port, _requirePin(device));
    await _enqueue(blobUuid, 'download', device.deviceId, 0);
    await repo.db.customStatement(
      "UPDATE sync_blob_queue SET status = 'queued', retry_count = 0, updated_at = ? WHERE blob_uuid = ? AND direction = 'download' AND target_device_id = ?",
      [DateTime.now().millisecondsSinceEpoch, blobUuid, device.deviceId],
    );
    final res = await _downloadQueued(
      dio,
      device.deviceId,
      onlyUuid: blobUuid,
      fromPrimary: isPrimaryVaultPeer(device),
      onProgress: (f, s) => onProgress?.call(SyncProgress(f, s)),
    );
    if (res.downloaded > 0) {
      repo.notifyExternalChange();
      return true;
    }
    return false;
  }

  /// Counts queued/failed blob tasks for a device (shown in the sync UI).
  Future<({int pending, int failed})> blobQueueStats(String deviceId) async {
    final pending = await repo.db
        .customSelect(
          "SELECT COUNT(*) AS c FROM sync_blob_queue WHERE target_device_id = ? AND status IN ('queued','failed')",
          variables: [d.Variable(deviceId)],
        )
        .getSingle();
    final failed = await repo.db
        .customSelect(
          "SELECT COUNT(*) AS c FROM sync_blob_queue WHERE target_device_id = ? AND status = 'failed'",
          variables: [d.Variable(deviceId)],
        )
        .getSingle();
    return (
      pending: (pending.data['c'] as num?)?.toInt() ?? 0,
      failed: (failed.data['c'] as num?)?.toInt() ?? 0,
    );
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
    String pinnedCertSha256 = '',
    required Future<void> Function() onChanged,
    void Function(bool connected)? onState,
  }) async {
    await close();
    _closed = false;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final sig = SyncAuth.sign(
      syncKey: syncKey,
      deviceId: deviceId,
      tsMs: ts,
      method: 'GET',
      path: '/ws',
      body: const [],
    );
    try {
      final uri = Uri(
        scheme: 'wss',
        host: host,
        port: port,
        path: '/ws',
        queryParameters: {'device': deviceId, 'ts': '$ts', 'sig': sig},
      );
      final client = createPinnedHttpClient(
        pinnedSha256Hex: pinnedCertSha256,
        allowUnpinned: pinnedCertSha256.isEmpty,
        connectTimeout: const Duration(seconds: 8),
      );
      final socket = await WebSocket.connect(
        uri.toString(),
        customClient: client,
      ).timeout(const Duration(seconds: 8));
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
