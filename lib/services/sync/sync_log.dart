import 'dart:convert';
import 'dart:io';

import '../../core/utils/safe_log.dart';

/// One non-sensitive history record of a sync run (no document titles, no
/// paths to vault files).
class SyncLogEntry {
  const SyncLogEntry({
    required this.at,
    required this.transport,
    required this.ok,
    required this.summary,
    this.pushed = 0,
    this.pulled = 0,
    this.applied = 0,
    this.conflicts = 0,
    this.blobsUp = 0,
    this.blobsDown = 0,
    this.blobsFailed = 0,
    this.deviceName = '',
  });

  final int at;
  final String transport; // lan | folder | drsync | backup
  final bool ok;
  final String summary;
  final int pushed;
  final int pulled;
  final int applied;
  final int conflicts;
  final int blobsUp;
  final int blobsDown;
  final int blobsFailed;
  final String deviceName;

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(at);

  String get transportLabelRu => switch (transport) {
        'lan' => 'LAN',
        'folder' => 'Папка / облако',
        'drsync' => '.drsync',
        'backup' => 'Бэкап',
        _ => transport,
      };

  Map<String, dynamic> toJson() => {
        'at': at,
        'transport': transport,
        'ok': ok,
        'summary': summary,
        'pushed': pushed,
        'pulled': pulled,
        'applied': applied,
        'conflicts': conflicts,
        'blobs_up': blobsUp,
        'blobs_down': blobsDown,
        'blobs_failed': blobsFailed,
        'device_name': deviceName,
      };

  factory SyncLogEntry.fromJson(Map<String, dynamic> json) => SyncLogEntry(
        at: (json['at'] as num?)?.toInt() ?? 0,
        transport: (json['transport'] ?? '').toString(),
        ok: json['ok'] != false,
        summary: (json['summary'] ?? '').toString(),
        pushed: (json['pushed'] as num?)?.toInt() ?? 0,
        pulled: (json['pulled'] as num?)?.toInt() ?? 0,
        applied: (json['applied'] as num?)?.toInt() ?? 0,
        conflicts: (json['conflicts'] as num?)?.toInt() ?? 0,
        blobsUp: (json['blobs_up'] as num?)?.toInt() ?? 0,
        blobsDown: (json['blobs_down'] as num?)?.toInt() ?? 0,
        blobsFailed: (json['blobs_failed'] as num?)?.toInt() ?? 0,
        deviceName: (json['device_name'] ?? '').toString(),
      );
}

/// Persists the sync history in `vault/sync_log.json` (newest first, capped).
class SyncLogStore {
  SyncLogStore({required this.file, this.cap = 100});

  final File file;
  final int cap;

  List<SyncLogEntry> read() {
    try {
      if (!file.existsSync()) return const [];
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! List) return const [];
      final out = <SyncLogEntry>[];
      for (final e in decoded) {
        try {
          out.add(SyncLogEntry.fromJson((e as Map).cast<String, dynamic>()));
        } catch (_) {}
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> append(SyncLogEntry entry) async {
    try {
      final list = read();
      final next = [entry, ...list];
      if (next.length > cap) next.removeRange(cap, next.length);
      if (!file.parent.existsSync()) file.parent.createSync(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(next.map((e) => e.toJson()).toList()), flush: true);
      if (file.existsSync()) await file.delete();
      await tmp.rename(file.path);
    } catch (e) {
      SafeLog.warn('Sync log write failed: ${e.runtimeType}', name: 'sync');
    }
  }

  Future<void> clear() async {
    try {
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }
}
