import 'dart:convert';
import 'dart:typed_data';

enum TgTopicType {
  delta('DELTA', '#dr_sync_delta', 'Метаданные и HLC-дельты'),
  blobInbox('BLOB_INBOX', '#dr_blobs_inbox', 'Входящие зашифрованные сканы'),
  onDemand('ON_DEMAND', '#dr_on_demand', 'Запросы оригиналов по требованию'),
  control('CONTROL', '#dr_control', 'Подписанные команды питания/статуса'),
  aiBrief('AI_BRIEF', '#dr_ai_brief', 'Сводки сроков и AI-отчёты');

  const TgTopicType(this.dbValue, this.hashtag, this.labelRu);
  final String dbValue;
  final String hashtag;
  final String labelRu;

  static TgTopicType fromDb(String raw) => TgTopicType.values.firstWhere(
    (e) => e.dbValue == raw,
    orElse: () => TgTopicType.delta,
  );
}

enum TgRemoteCommand { sleep, wake, status, abort }

class TgChunkEnvelope {
  const TgChunkEnvelope({
    required this.transferId,
    required this.index,
    required this.total,
    required this.fullSha256,
    required this.bytes,
  });

  final String transferId;
  final int index;
  final int total;
  final String fullSha256;
  final Uint8List bytes;

  /// Serializes header JSON + 4-byte length prefix + chunk bytes.
  Uint8List encode() {
    final header = utf8.encode(
      jsonEncode({
        'tid': transferId,
        'i': index,
        'n': total,
        'sha256': fullSha256,
      }),
    );
    final out = Uint8List(4 + header.length + bytes.length);
    ByteData.sublistView(out).setUint32(0, header.length, Endian.big);
    out.setRange(4, 4 + header.length, header);
    out.setRange(4 + header.length, out.length, bytes);
    return out;
  }

  static TgChunkEnvelope decode(Uint8List raw) {
    if (raw.length < 4) {
      throw const FormatException('TG chunk envelope too short.');
    }
    final hLen = ByteData.sublistView(raw).getUint32(0, Endian.big);
    if (hLen <= 0 || 4 + hLen > raw.length) {
      throw const FormatException('Invalid TG chunk header length.');
    }
    final h = (jsonDecode(utf8.decode(raw.sublist(4, 4 + hLen))) as Map)
        .cast<String, dynamic>();
    return TgChunkEnvelope(
      transferId: (h['tid'] ?? '').toString(),
      index: (h['i'] as num?)?.toInt() ?? 0,
      total: (h['n'] as num?)?.toInt() ?? 1,
      fullSha256: (h['sha256'] ?? '').toString(),
      bytes: Uint8List.fromList(raw.sublist(4 + hLen)),
    );
  }
}

class TgQueueStats {
  const TgQueueStats({
    required this.pending,
    required this.sent,
    required this.failed,
  });

  final int pending;
  final int sent;
  final int failed;

  int get total => pending + sent + failed;
}
