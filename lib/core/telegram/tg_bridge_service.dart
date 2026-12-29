import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_pkg;
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../crypto/e2ee_v2.dart';
import '../database/app_database.dart';
import 'tg_bridge_models.dart';

/// Adaptive rate limiter handling Telegram `FLOOD_WAIT_X` backoff per topic.
class TgRateLimiter {
  TgRateLimiter({
    this.minInterval = const Duration(milliseconds: 350),
  });

  final Duration minInterval;
  final Map<TgTopicType, DateTime> _nextAllowedUtc = {};
  Duration _backoffPenalty = Duration.zero;

  Duration waitTimeFor(TgTopicType topic, {DateTime? nowUtc}) {
    final now = nowUtc ?? DateTime.now().toUtc();
    final allowed = _nextAllowedUtc[topic];
    if (allowed == null || !allowed.isAfter(now)) return Duration.zero;
    return allowed.difference(now);
  }

  void recordSend(TgTopicType topic, {DateTime? nowUtc}) {
    final now = nowUtc ?? DateTime.now().toUtc();
    _nextAllowedUtc[topic] = now.add(minInterval + _backoffPenalty);
    if (_backoffPenalty > Duration.zero) {
      final reducedMs = (_backoffPenalty.inMilliseconds * 0.7).round();
      _backoffPenalty = reducedMs < 100
          ? Duration.zero
          : Duration(milliseconds: reducedMs);
    }
  }

  void handleFloodWait(
    TgTopicType topic,
    int retryAfterSeconds, {
    DateTime? nowUtc,
  }) {
    final now = nowUtc ?? DateTime.now().toUtc();
    final wait = Duration(seconds: retryAfterSeconds.clamp(1, 3600));
    _backoffPenalty = wait;
    _nextAllowedUtc[topic] = now.add(wait);
  }
}

/// Splits payloads into 19.5 MiB chunks (below Telegram's 20 MiB bot limit)
/// and reassembles with SHA-256 integrity verification.
class TgChunker {
  const TgChunker._();

  static const int defaultChunkBytes = 20447232; // 19.5 MiB

  static List<TgChunkEnvelope> split(
    Uint8List payload, {
    required String transferId,
    int maxChunkBytes = defaultChunkBytes,
  }) {
    if (maxChunkBytes <= 0) {
      throw ArgumentError('maxChunkBytes must be positive.');
    }
    final digest = crypto_pkg.sha256.convert(payload).toString();
    if (payload.isEmpty) {
      return [
        TgChunkEnvelope(
          transferId: transferId,
          index: 0,
          total: 1,
          fullSha256: digest,
          bytes: Uint8List(0),
        ),
      ];
    }
    final total = (payload.length + maxChunkBytes - 1) ~/ maxChunkBytes;
    final out = <TgChunkEnvelope>[];
    for (var i = 0; i < total; i++) {
      final start = i * maxChunkBytes;
      final end = (start + maxChunkBytes < payload.length)
          ? start + maxChunkBytes
          : payload.length;
      out.add(
        TgChunkEnvelope(
          transferId: transferId,
          index: i,
          total: total,
          fullSha256: digest,
          bytes: Uint8List.fromList(payload.sublist(start, end)),
        ),
      );
    }
    return out;
  }

  static Uint8List reassemble(List<TgChunkEnvelope> chunks) {
    if (chunks.isEmpty) {
      throw const FormatException('No chunks to reassemble.');
    }
    final sorted = [...chunks]..sort((a, b) => a.index.compareTo(b.index));
    final expectedTotal = sorted.first.total;
    final expectedHash = sorted.first.fullSha256;
    if (sorted.length != expectedTotal) {
      throw FormatException(
        'Incomplete chunk set: got ${sorted.length}/$expectedTotal.',
      );
    }
    final builder = BytesBuilder(copy: false);
    for (var i = 0; i < sorted.length; i++) {
      if (sorted[i].index != i) {
        throw FormatException('Missing chunk index $i.');
      }
      builder.add(sorted[i].bytes);
    }
    final combined = builder.toBytes();
    final actualHash = crypto_pkg.sha256.convert(combined).toString();
    if (actualHash != expectedHash) {
      throw const FormatException('Reassembled payload SHA-256 mismatch.');
    }
    return combined;
  }
}

class TgSendResult {
  const TgSendResult({
    required this.ok,
    this.floodWaitSeconds,
    this.error,
  });

  final bool ok;
  final int? floodWaitSeconds;
  final String? error;
}

abstract interface class TgBridgeTransport {
  Future<TgSendResult> sendEncryptedBlob({
    required TgTopicType topic,
    required String pseudonymizedFileName,
    required Uint8List cipherBytes,
  });
}

/// Optional Telegram Supergroup Topic transport using Bot API over HTTPS.
/// Sends ONLY XChaCha20-Poly1305 encrypted `dr_<hash>.bin` blobs — never
/// plaintext names, OCR text, or metadata.
class TelegramBotTopicTransport implements TgBridgeTransport {
  TelegramBotTopicTransport({
    required this.botToken,
    required this.supergroupChatId,
    this.topicThreadIds = const {},
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final String botToken;
  final String supergroupChatId;
  final Map<TgTopicType, int> topicThreadIds;
  final Dio _dio;

  @override
  Future<TgSendResult> sendEncryptedBlob({
    required TgTopicType topic,
    required String pseudonymizedFileName,
    required Uint8List cipherBytes,
  }) async {
    if (botToken.trim().isEmpty || supergroupChatId.trim().isEmpty) {
      return const TgSendResult(ok: false, error: 'tg_not_configured');
    }
    final threadId = topicThreadIds[topic];
    try {
      final form = FormData.fromMap({
        'chat_id': supergroupChatId.trim(),
        if (threadId != null && threadId > 0) 'message_thread_id': threadId,
        'document': MultipartFile.fromBytes(
          cipherBytes,
          filename: pseudonymizedFileName,
        ),
      });
      final resp = await _dio.post<Map<String, dynamic>>(
        'https://api.telegram.org/bot${botToken.trim()}/sendDocument',
        data: form,
        options: Options(validateStatus: (s) => s != null && s < 600),
      );
      if (resp.statusCode == 429) {
        final retryAfter =
            ((resp.data?['parameters'] as Map?)?['retry_after'] as num?)
                ?.toInt() ??
            5;
        return TgSendResult(ok: false, floodWaitSeconds: retryAfter);
      }
      if (resp.statusCode != null &&
          resp.statusCode! >= 200 &&
          resp.statusCode! < 300) {
        return const TgSendResult(ok: true);
      }
      return TgSendResult(ok: false, error: 'HTTP ${resp.statusCode}');
    } catch (e) {
      return TgSendResult(ok: false, error: '${e.runtimeType}');
    }
  }
}

/// Persistent Zero-Knowledge Telegram E2EE bridge queue (TZ v2.0 §4 & §7.1).
class TgBridgeService {
  TgBridgeService({
    required this.db,
    TgRateLimiter? rateLimiter,
    Uuid? uuid,
  }) : rateLimiter = rateLimiter ?? TgRateLimiter(),
       _uuid = uuid ?? const Uuid();

  final AppDatabase db;
  final TgRateLimiter rateLimiter;
  final Uuid _uuid;

  /// Pads to 64 KiB, encrypts with XChaCha20-Poly1305 (`K_TG_PAYLOAD`), splits
  /// into <= 19.5 MiB chunks if needed, and inserts into `tg_bridge_queue`.
  Future<List<String>> enqueuePayload({
    required TgTopicType topic,
    required Uint8List plainBytes,
    required Uint8List tgPayloadKey32,
    required Uint8List fileNameSalt,
    String? resourceId,
    int maxChunkBytes = TgChunker.defaultChunkBytes,
  }) async {
    final cipher = await E2eeV2Engine.encryptTgPayload(
      plainBytes,
      tgPayloadKey32,
    );
    try {
      final transferId = resourceId ?? _uuid.v4();
      final chunks = TgChunker.split(
        cipher,
        transferId: transferId,
        maxChunkBytes: maxChunkBytes,
      );
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final ids = <String>[];
      for (final chunk in chunks) {
        final encoded = chunk.encode();
        final id = _uuid.v4();
        final hash = crypto_pkg.sha256.convert(encoded).toString();
        await db.into(db.tgBridgeQueues).insert(
          TgBridgeQueuesCompanion.insert(
            id: id,
            topicType: topic.dbValue,
            payloadCipherBlob: encoded,
            payloadBlake3Hash: hash,
            createdAtUtc: nowMs,
            updatedAtUtc: nowMs,
          ),
        );
        ids.add(id);
      }
      return ids;
    } finally {
      Zeroize.bytes(cipher);
    }
  }

  Future<({int sent, int failed, int deferred})> flushQueue({
    required TgBridgeTransport transport,
    required Uint8List fileNameSalt,
    int maxItems = 25,
  }) async {
    final rows =
        await (db.select(db.tgBridgeQueues)
              ..where((t) => t.status.equals('PENDING'))
              ..orderBy([(t) => d.OrderingTerm.asc(t.createdAtUtc)])
              ..limit(maxItems))
            .get();
    var sent = 0;
    var failed = 0;
    var deferred = 0;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    for (final row in rows) {
      final topic = TgTopicType.fromDb(row.topicType);
      if (rateLimiter.waitTimeFor(topic) > Duration.zero) {
        deferred++;
        continue;
      }
      final fileName = E2eeV2Engine.pseudonymizeBlobName(row.id, fileNameSalt);
      final res = await transport.sendEncryptedBlob(
        topic: topic,
        pseudonymizedFileName: fileName,
        cipherBytes: row.payloadCipherBlob,
      );
      if (res.ok) {
        rateLimiter.recordSend(topic);
        await (db.update(db.tgBridgeQueues)..where((t) => t.id.equals(row.id)))
            .write(
              TgBridgeQueuesCompanion(
                status: const d.Value('SENT'),
                updatedAtUtc: d.Value(nowMs),
              ),
            );
        sent++;
      } else if (res.floodWaitSeconds != null) {
        rateLimiter.handleFloodWait(topic, res.floodWaitSeconds!);
        await (db.update(db.tgBridgeQueues)..where((t) => t.id.equals(row.id)))
            .write(
              TgBridgeQueuesCompanion(
                retryCount: d.Value(row.retryCount + 1),
                updatedAtUtc: d.Value(nowMs),
              ),
            );
        deferred++;
      } else {
        final nextRetries = row.retryCount + 1;
        await (db.update(db.tgBridgeQueues)..where((t) => t.id.equals(row.id)))
            .write(
              TgBridgeQueuesCompanion(
                retryCount: d.Value(nextRetries),
                status: d.Value(nextRetries >= 5 ? 'FAILED' : 'PENDING'),
                updatedAtUtc: d.Value(nowMs),
              ),
            );
        failed++;
      }
    }
    return (sent: sent, failed: failed, deferred: deferred);
  }

  Future<TgQueueStats> stats() async {
    final rows = await db.select(db.tgBridgeQueues).get();
    var pending = 0;
    var sent = 0;
    var failed = 0;
    for (final r in rows) {
      if (r.status == 'SENT') {
        sent++;
      } else if (r.status == 'FAILED') {
        failed++;
      } else {
        pending++;
      }
    }
    return TgQueueStats(pending: pending, sent: sent, failed: failed);
  }

  Future<SignedControlPacket> createSignedCommand({
    required TgRemoteCommand command,
    Map<String, dynamic> args = const {},
    required int seqNo,
    required Uint8List controlSeed32,
  }) async {
    final kp = await E2eeV2Engine.deriveControlKeyPair(controlSeed32);
    return E2eeV2Engine.signControlCommand(
      command: command.name,
      args: args,
      seqNo: seqNo,
      keyPair: kp,
    );
  }

  Future<({bool ok, String reason})> verifyCommand({
    required SignedControlPacket packet,
    required Uint8List controlSeed32,
    required AntiReplayVerifier verifier,
  }) async {
    final kp = await E2eeV2Engine.deriveControlKeyPair(controlSeed32);
    final pub = await kp.extractPublicKey();
    return verifier.verify(packet, publicKey: pub);
  }

  /// Helper to serialize and queue a signed control command in `#dr_control`.
  Future<List<String>> enqueueControlCommand({
    required SignedControlPacket packet,
    required Uint8List tgPayloadKey32,
    required Uint8List fileNameSalt,
  }) => enqueuePayload(
    topic: TgTopicType.control,
    plainBytes: Uint8List.fromList(utf8.encode(jsonEncode(packet.toJson()))),
    tgPayloadKey32: tgPayloadKey32,
    fileNameSalt: fileNameSalt,
  );
}
