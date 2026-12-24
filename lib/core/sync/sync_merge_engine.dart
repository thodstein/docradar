import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../utils/safe_log.dart';
import 'hlc_clock.dart';

class ChangelogEntry {
  const ChangelogEntry({
    this.seqId,
    required this.hlcTs,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.originDeviceId,
  });

  final int? seqId;
  final String hlcTs;
  final String entityType;
  final String entityId;
  final String operation; // upsert | delete
  final Map<String, dynamic> payload;
  final String originDeviceId;

  Map<String, dynamic> toJson() => {
    'hlc_ts': hlcTs,
    'entity_type': entityType,
    'entity_id': entityId,
    'operation': operation,
    'payload': payload,
    'origin_device_id': originDeviceId,
  };

  factory ChangelogEntry.fromJson(Map<String, dynamic> json) => ChangelogEntry(
    hlcTs: json['hlc_ts'].toString(),
    entityType: json['entity_type'].toString(),
    entityId: json['entity_id'].toString(),
    operation: (json['operation'] ?? 'upsert').toString(),
    payload: ((json['payload'] as Map?) ?? const {}).cast<String, dynamic>(),
    originDeviceId: (json['origin_device_id'] ?? '').toString(),
  );
}

class PushAck {
  const PushAck({
    required this.appliedCount,
    required this.conflictsCount,
    required this.ackHlc,
  });
  final int appliedCount;
  final int conflictsCount;
  final String ackHlc;
  Map<String, dynamic> toJson() => {
    'applied_count': appliedCount,
    'conflicts_count': conflictsCount,
    'ack_hlc': ackHlc,
  };
}

class HandshakeInfo {
  const HandshakeInfo({
    required this.schemaVersion,
    required this.latestHlc,
    required this.pendingBlobsCount,
    this.vaultId = '',
    this.vaultKcv = '',
    this.deviceId = '',
    this.deviceName = '',
  });

  final int schemaVersion;
  final String latestHlc;
  final int pendingBlobsCount;
  final String vaultId;
  final String vaultKcv;
  final String deviceId;
  final String deviceName;

  Map<String, dynamic> toJson() => {
    'schema_version': schemaVersion,
    'latest_hlc': latestHlc,
    'pending_blobs_count': pendingBlobsCount,
    'vault_id': vaultId,
    'vault_kcv': vaultKcv,
    'device_id': deviceId,
    'device_name': deviceName,
  };

  factory HandshakeInfo.fromJson(Map<String, dynamic> json) => HandshakeInfo(
    schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
    latestHlc: (json['latest_hlc'] ?? '').toString(),
    pendingBlobsCount: (json['pending_blobs_count'] as num?)?.toInt() ?? 0,
    vaultId: (json['vault_id'] ?? '').toString(),
    vaultKcv: (json['vault_kcv'] ?? '').toString(),
    deviceId: (json['device_id'] ?? '').toString(),
    deviceName: (json['device_name'] ?? '').toString(),
  );
}

class ApplyResult {
  const ApplyResult({
    required this.appliedCount,
    required this.conflictCount,
    required this.ackHlc,
    this.conflicts = const [],
  });
  final int appliedCount;
  final int conflictCount;
  final String ackHlc;
  final List<Map<String, dynamic>> conflicts;
}

class _EntitySpec {
  const _EntitySpec(
    this.table,
    this.pk,
    this.fields, {
    this.fieldLevel = false,
    this.appendOnly = false,
    this.hasDeleted = false,
    this.localOnlyFields = const {},
  });
  final String table;
  final List<String> pk;
  final Set<String> fields;
  final bool fieldLevel;
  final bool appendOnly;
  final bool hasDeleted;

  /// Columns whose value is local to the device (e.g. download policy) and
  /// must never be overwritten by remote updates; inserts still take the
  /// remote value.
  final Set<String> localOnlyFields;
}

const _metaFields = {'field_hlcs_json', 'hlc_updated_at', 'origin_device_id'};

const _specs = <String, _EntitySpec>{
  'workspace': _EntitySpec(
    'workspaces',
    ['id'],
    {
      'id',
      'name',
      'icon',
      'color_hex',
      'is_private',
      'sort_order',
      'is_deleted',
      'deleted_at',
      'hlc_updated_at',
      'origin_device_id',
      'field_hlcs_json',
      'updated_at',
    },
    fieldLevel: true,
    hasDeleted: true,
  ),
  'document': _EntitySpec(
    'documents',
    ['id'],
    {
      'id',
      'workspace_id',
      'doc_type',
      'title',
      'doc_number',
      'external_number',
      'issuer',
      'owner_name',
      'category',
      'issue_date',
      'due_date',
      'lead_time_days',
      'is_perpetual',
      'deadline_mode',
      'workdays_count',
      'buffer_days_json',
      'status_override',
      'recurrence_rule',
      'parent_version_id',
      'estimated_cost',
      'currency',
      'cost_amount',
      'cost_currency',
      'physical_location',
      'custody_status',
      'custody_holder',
      'custody_given_at',
      'custody_return_due',
      'custom_fields_json',
      'notes',
      'is_inbox',
      'folder_id',
      'is_archived',
      'archived_at',
      'physical_status',
      'inventory_code',
      'retention_until',
      'is_locked',
      'is_pinned_offline',
      'auto_routed_rule_id',
      'routing_confidence',
      'routing_confirmed',
      'is_deleted',
      'deleted_at',
      'hlc_updated_at',
      'origin_device_id',
      'field_hlcs_json',
      'created_at',
      'updated_at',
    },
    fieldLevel: true,
    hasDeleted: true,
  ),
  'action_item': _EntitySpec(
    'action_items',
    ['id'],
    {
      'id',
      'document_id',
      'item_number',
      'description',
      'assignee',
      'original_due_date',
      'due_date',
      'status',
      'completed_at',
      'notes',
      'sort_order',
      'is_deleted',
      'deleted_at',
      'hlc_updated_at',
      'origin_device_id',
      'field_hlcs_json',
      'updated_at',
    },
    fieldLevel: true,
    hasDeleted: true,
  ),
  'attachment': _EntitySpec(
    'attachments',
    ['id'],
    {
      'id',
      'document_id',
      'action_item_id',
      'role',
      'parent_attachment_id',
      'original_filename',
      'mime_type',
      'size_bytes',
      'page_count',
      'blob_uuid',
      'thumb_blob_uuid',
      'thumb_nonce_b64',
      'nonce_b64',
      'sha256_hash',
      'local_state',
      'is_cached_locally',
      'synced_to_primary',
      'last_accessed_at',
      'ocr_status',
      'ocr_quality_score',
      'ocr_text_gz',
      'sort_order',
      'is_deleted',
      'deleted_at',
      'hlc_updated_at',
      'origin_device_id',
      'created_at',
    },
    hasDeleted: true,
    localOnlyFields: {
      'local_state',
      'is_cached_locally',
      'synced_to_primary',
      'last_accessed_at',
    },
  ),
  'tag': _EntitySpec(
    'tags',
    ['id'],
    {
      'id',
      'name',
      'color_hex',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
    },
    hasDeleted: true,
  ),
  'document_tag': _EntitySpec(
    'document_tags',
    ['document_id', 'tag_id'],
    {'document_id', 'tag_id', 'is_deleted', 'hlc_updated_at'},
    hasDeleted: true,
  ),
  'link': _EntitySpec(
    'document_links',
    ['id'],
    {
      'id',
      'source_doc_id',
      'target_doc_id',
      'link_type',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
      'created_at',
    },
    hasDeleted: true,
  ),
  'dossier': _EntitySpec(
    'dossiers',
    ['id'],
    {
      'id',
      'workspace_id',
      'name',
      'description',
      'owner_filter',
      'is_pinned',
      'is_deleted',
      'deleted_at',
      'hlc_updated_at',
      'origin_device_id',
      'field_hlcs_json',
      'updated_at',
    },
    fieldLevel: true,
    hasDeleted: true,
  ),
  'dossier_req': _EntitySpec(
    'dossier_requirements',
    ['id'],
    {
      'id',
      'dossier_id',
      'title',
      'linked_document_id',
      'auto_match_rule_json',
      'is_mandatory',
      'sort_order',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
      'updated_at',
    },
    hasDeleted: true,
  ),
  'audit': _EntitySpec(
    'audit_log',
    ['id'],
    {
      'id',
      'document_id',
      'action_item_id',
      'event_type',
      'payload_json',
      'hlc_updated_at',
      'origin_device_id',
      'created_at',
    },
    appendOnly: true,
  ),
  'preset': _EntitySpec(
    'saved_presets',
    ['id'],
    {
      'id',
      'preset_type',
      'name',
      'config_json',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
      'updated_at',
    },
    hasDeleted: true,
  ),
  'archive_folder': _EntitySpec(
    'archive_folders',
    ['id'],
    {
      'id',
      'workspace_id',
      'parent_id',
      'name',
      'description',
      'icon',
      'color_hex',
      'is_pinned_offline',
      'sort_order',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
      'created_at',
    },
    hasDeleted: true,
  ),
  'smart_folder': _EntitySpec(
    'smart_folders',
    ['id'],
    {
      'id',
      'workspace_id',
      'name',
      'icon',
      'color_hex',
      'filter_query_json',
      'sort_order',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
      'updated_at',
    },
    hasDeleted: true,
  ),
  'routing_rule': _EntitySpec(
    'routing_rules',
    ['id'],
    {
      'id',
      'workspace_id',
      'name',
      'priority',
      'is_enabled',
      'conditions_json',
      'target_folder_id',
      'target_path_template',
      'actions_json',
      'min_confidence',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
    },
    hasDeleted: true,
  ),
  'classifier_term': _EntitySpec(
    'folder_classifier_terms',
    ['folder_id', 'term'],
    {
      'folder_id',
      'term',
      'manual_weight',
      'learned_count',
      'updated_at',
      'is_deleted',
      'hlc_updated_at',
      'origin_device_id',
    },
    hasDeleted: true,
  ),
  'routing_batch': _EntitySpec(
    'routing_batches',
    ['id'],
    {
      'id',
      'description',
      'moves_json',
      'is_reverted',
      'is_deleted',
      'created_at',
      'hlc_updated_at',
      'origin_device_id',
    },
    hasDeleted: true,
  ),
};

/// Field-level merge engine implementing section 9.4:
/// * different fields merge automatically via `field_hlcs_json`;
/// * same field changed on both sides → LWW + row in `sync_conflicts`;
/// * audit log is append-only (nothing is lost); attachments merge via LWW
///   while keeping the local-only `local_state` column device-specific;
/// * update wins over delete, with a conflict record.
class SyncMergeEngine {
  SyncMergeEngine({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;

  Future<ApplyResult> applyEntries(
    AppDatabase db,
    List<ChangelogEntry> entries, {
    required String localDeviceId,
    String remoteDeviceName = 'Удалённое устройство',
    HlcClock? clock,
  }) async {
    var applied = 0;
    var conflicts = 0;
    final conflictRows = <Map<String, dynamic>>[];
    var ackHlc = clock?.last ?? '';
    // Changelog entries are ordered by HLC, so a child row (e.g. audit_log for
    // `created`) can arrive just before its parent document. Defer foreign-key
    // checks to commit (callers always wrap this in a transaction) so the
    // whole batch applies atomically.
    await db.customStatement('PRAGMA defer_foreign_keys = ON');

    for (final entry in entries) {
      if (entry.hlcTs.compareTo(ackHlc) > 0) ackHlc = entry.hlcTs;
      clock?.observe(entry.hlcTs);
      final spec = _specs[entry.entityType];
      if (spec == null) {
        SafeLog.warn(
          'Unknown sync entity type: ${entry.entityType}',
          name: 'sync',
        );
        continue;
      }
      final result = await _applyOne(
        db,
        spec,
        entry,
        localDeviceId,
        remoteDeviceName,
        conflictRows,
      );
      applied += result.applied;
      conflicts += result.conflicts;
      // Relay: store remote-origin entries in the local log so other paired
      // devices can receive transitive changes through this device.
      await _storeRelayEntry(db, entry);
    }
    SafeLog.info(
      'Sync merge: applied=$applied conflicts=$conflicts',
      name: 'sync',
    );
    return ApplyResult(
      appliedCount: applied,
      conflictCount: conflicts,
      ackHlc: ackHlc,
      conflicts: conflictRows,
    );
  }

  Future<void> _storeRelayEntry(AppDatabase db, ChangelogEntry entry) async {
    await db
        .into(db.syncChangelogs)
        .insert(
          SyncChangelogsCompanion.insert(
            hlcTs: entry.hlcTs,
            entityType: entry.entityType,
            entityId: entry.entityId,
            operation: entry.operation,
            payloadJson: jsonEncode(entry.payload),
            originDeviceId: entry.originDeviceId,
          ),
          mode: d.InsertMode.insertOrIgnore,
        );
  }

  Future<({int applied, int conflicts})> _applyOne(
    AppDatabase db,
    _EntitySpec spec,
    ChangelogEntry entry,
    String localDeviceId,
    String remoteDeviceName,
    List<Map<String, dynamic>> conflictsOut,
  ) async {
    final remote = _normalizePayload(spec, entry.payload);
    if (entry.operation == 'delete' && spec.hasDeleted) {
      // A delete changelog entry is a tombstone even if the payload snapshot
      // still carries is_deleted = 0 (e.g. purge logs the row before deleting
      // it locally).
      remote['is_deleted'] = 1;
      if (spec.pk.length == 1 && remote[spec.pk.first] == null) {
        remote[spec.pk.first] = entry.entityId;
      }
      if (spec.fields.contains('deleted_at') && remote['deleted_at'] == null) {
        remote['deleted_at'] = DateTime.now().millisecondsSinceEpoch;
      }
    }
    final where = spec.pk.map((k) => '$k = ?').join(' AND ');
    final pkValues = spec.pk.map((k) => _dbValue(k, remote[k])).toList();
    final localRows = await db
        .customSelect(
          'SELECT * FROM ${spec.table} WHERE $where LIMIT 1',
          variables: pkValues.map(d.Variable.new).toList(),
        )
        .get();
    final local = localRows.isEmpty
        ? null
        : Map<String, dynamic>.from(localRows.first.data);

    if (local == null) {
      if (entry.operation != 'delete') {
        // Do not resurrect a row after a newer local purge tombstone: a stale
        // offline upsert with an older HLC must stay ignored.
        final tomb = await db
            .customSelect(
              'SELECT hlc_ts, operation FROM sync_changelog WHERE entity_type = ? AND entity_id = ? ORDER BY seq_id DESC LIMIT 1',
              variables: [
                d.Variable(entry.entityType),
                d.Variable(entry.entityId),
              ],
            )
            .get();
        if (tomb.isNotEmpty &&
            tomb.first.data['operation']?.toString() == 'delete' &&
            (tomb.first.data['hlc_ts']?.toString() ?? '').compareTo(
                  entry.hlcTs,
                ) >=
                0) {
          return (applied: 0, conflicts: 0);
        }
      }
      // Append-only and regular entities both insert new remote rows. A
      // malformed/minimal tombstone payload may lack required NOT NULL columns:
      // skip that single row instead of aborting the whole merge batch.
      try {
        await _insertRow(db, spec, remote);
        return (applied: 1, conflicts: 0);
      } catch (e) {
        SafeLog.warn(
          'Merge insert skipped for ${entry.entityType}/${entry.entityId}: ${e.runtimeType}',
          name: 'sync',
        );
        return (applied: 0, conflicts: 0);
      }
    }

    if (spec.appendOnly) {
      // Append-only: an existing row is never overwritten (audit log).
      return (applied: 0, conflicts: 0);
    }

    final localDeleted = (local['is_deleted'] as num?)?.toInt() == 1;
    final remoteDeleted = (remote['is_deleted'] as num?)?.toInt() == 1;
    final localHlc = (local['hlc_updated_at'] ?? '').toString();
    final remoteHlc = entry.hlcTs;
    final localFields = _decodeFieldHlcs(local['field_hlcs_json']);

    // Update wins over delete: a delete cannot override a newer local edit.
    if (remoteDeleted && !localDeleted) {
      var localHasNewerEdit = false;
      for (final f in localFields.entries) {
        if (f.key == 'is_deleted' || f.key == 'deleted_at') continue;
        if (f.value.compareTo(remoteHlc) > 0) {
          localHasNewerEdit = true;
          break;
        }
      }
      if (localHasNewerEdit || localHlc.compareTo(remoteHlc) > 0) {
        await _recordConflict(
          db,
          entry.entityType,
          entry.entityId,
          'is_deleted',
          local['is_deleted'],
          1,
          remoteDeviceName,
          conflictsOut,
        );
        return (applied: 0, conflicts: 1);
      }
    }
    if (!remoteDeleted && localDeleted) {
      await _recordConflict(
        db,
        entry.entityType,
        entry.entityId,
        'is_deleted',
        1,
        0,
        remoteDeviceName,
        conflictsOut,
      );
    }

    if (!spec.fieldLevel) {
      // Whole-row LWW for entities without field_hlcs_json.
      if (remoteHlc.compareTo(localHlc) < 0) {
        if (remoteDeleted == localDeleted) {
          // Stale remote update — ignore silently unless it's a genuine
          // competing change to the same row (still useful to surface).
          final differs = spec.fields.any(
            (f) =>
                !_metaFields.contains(f) &&
                !spec.localOnlyFields.contains(f) &&
                !_equal(local[f], remote[f]),
          );
          if (differs && !remoteDeleted) {
            Map<String, dynamic> withoutLocalOnly(
              Map<String, dynamic> source,
            ) => {
              for (final e in source.entries)
                if (!spec.localOnlyFields.contains(e.key)) e.key: e.value,
            };
            await _recordConflict(
              db,
              entry.entityType,
              entry.entityId,
              '*',
              withoutLocalOnly(local),
              withoutLocalOnly(remote),
              remoteDeviceName,
              conflictsOut,
            );
            return (applied: 0, conflicts: 1);
          }
        }
        return (applied: 0, conflicts: 0);
      }
      if (remoteHlc == localHlc) return (applied: 0, conflicts: 0);
      await _updateRow(
        db,
        spec,
        _preserveLocalFields(spec, local, remote),
        pkValues,
      );
      return (applied: 1, conflicts: 0);
    }

    // Field-level merge.
    final merged = Map<String, dynamic>.from(local);
    final mergedHlcs = Map<String, String>.from(localFields);
    var changed = false;
    var conflictCount = 0;

    for (final field in spec.fields) {
      if (field == 'field_hlcs_json') continue;
      // Device-local columns (e.g. download policy) are never overwritten.
      if (spec.localOnlyFields.contains(field)) continue;
      // Metadata fields are derived after the merge.
      if (field == 'hlc_updated_at' || field == 'origin_device_id') continue;
      if (field == 'updated_at') {
        // Keep local updated_at unless remote is clearly newer and no conflict.
        final lv = (local['updated_at'] as num?)?.toInt() ?? 0;
        final rv = (remote['updated_at'] as num?)?.toInt() ?? 0;
        if (rv > lv) {
          merged['updated_at'] = rv;
          changed = true;
        }
        continue;
      }
      if (!remote.containsKey(field)) continue;
      final lv = local[field];
      final rv = remote[field];
      if (_equal(lv, rv)) {
        // Same value: no conflict, but remember the newer provenance.
        final localFieldHlc = mergedHlcs[field] ?? localHlc;
        if (remoteHlc.compareTo(localFieldHlc) > 0)
          mergedHlcs[field] = remoteHlc;
        continue;
      }
      final localFieldHlc = mergedHlcs[field] ?? localHlc;
      if (remoteHlc.compareTo(localFieldHlc) > 0) {
        merged[field] = rv;
        mergedHlcs[field] = remoteHlc;
        changed = true;
      } else if (remoteHlc.compareTo(localFieldHlc) < 0) {
        // Remote lost LWW for a genuinely different value → conflict record.
        await _recordConflict(
          db,
          entry.entityType,
          entry.entityId,
          field,
          lv,
          rv,
          remoteDeviceName,
          conflictsOut,
        );
        conflictCount++;
      }
    }

    // A restored remote row (update wins over local delete) applies is_deleted=0.
    if (!remoteDeleted && localDeleted) {
      merged['is_deleted'] = 0;
      merged['deleted_at'] = null;
      mergedHlcs['is_deleted'] = remoteHlc;
      mergedHlcs['deleted_at'] = remoteHlc;
      changed = true;
    } else if (remoteDeleted && !localDeleted) {
      // Apply delete only if it won (no newer local edit).
      final remoteDeleteHlc = remoteHlc;
      final newestLocal = mergedHlcs.entries
          .where((e) => e.key != 'is_deleted' && e.key != 'deleted_at')
          .fold<String>(
            localHlc,
            (m, e) => e.value.compareTo(m) > 0 ? e.value : m,
          );
      if (remoteDeleteHlc.compareTo(newestLocal) >= 0) {
        merged['is_deleted'] = 1;
        merged['deleted_at'] = remote['deleted_at'];
        mergedHlcs['is_deleted'] = remoteHlc;
        mergedHlcs['deleted_at'] = remoteHlc;
        changed = true;
      }
    }

    if (!changed && conflictCount == 0) {
      // Still advance the overall HLC for observability.
      if (remoteHlc.compareTo(localHlc) > 0) {
        merged['hlc_updated_at'] = remoteHlc;
        merged['field_hlcs_json'] = jsonEncode(mergedHlcs);
        await _updateRow(db, spec, merged, pkValues);
      }
      return (applied: 0, conflicts: 0);
    }

    final newest = [
      localHlc,
      remoteHlc,
      ...mergedHlcs.values,
    ].reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    merged['hlc_updated_at'] = newest;
    merged['field_hlcs_json'] = jsonEncode(mergedHlcs);
    if (remoteHlc == newest && changed)
      merged['origin_device_id'] = entry.originDeviceId;
    await _updateRow(db, spec, merged, pkValues);
    return (applied: changed ? 1 : 0, conflicts: conflictCount);
  }

  Future<void> _recordConflict(
    AppDatabase db,
    String entityType,
    String entityId,
    String field,
    Object? localValue,
    Object? remoteValue,
    String remoteDeviceName,
    List<Map<String, dynamic>> out,
  ) async {
    final id = _uuid.v4();
    final createdAt = DateTime.now().millisecondsSinceEpoch;
    final safeLocal = _jsonSafe(localValue);
    final safeRemote = _jsonSafe(remoteValue);
    final localJson = jsonEncode(safeLocal);
    final remoteJson = jsonEncode(safeRemote);
    await db
        .into(db.syncConflicts)
        .insert(
          SyncConflictsCompanion.insert(
            id: id,
            entityType: entityType,
            entityId: entityId,
            fieldName: field,
            localValueJson: d.Value(localJson),
            remoteValueJson: d.Value(remoteJson),
            remoteDeviceName: d.Value(remoteDeviceName),
            createdAt: createdAt,
          ),
        );
    out.add({
      'id': id,
      'entity_type': entityType,
      'entity_id': entityId,
      'field_name': field,
      'local_value': safeLocal,
      'remote_value': safeRemote,
      'remote_device_name': remoteDeviceName,
    });
    SafeLog.info(
      'Sync conflict recorded: $entityType/$entityId/$field',
      name: 'sync',
    );
  }

  Map<String, String> _decodeFieldHlcs(Object? raw) {
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw.toString()) as Map;
      return map.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  bool _equal(Object? a, Object? b) {
    if (a == null && b == null) return true;
    if (a is num && b is num) return a == b;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_equal(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  Object? _jsonSafe(Object? value) {
    if (value is Uint8List) return base64Encode(value);
    if (value is List) return value.map(_jsonSafe).toList();
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _jsonSafe(v)));
    }
    return value;
  }

  Map<String, dynamic> _preserveLocalFields(
    _EntitySpec spec,
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    if (spec.localOnlyFields.isEmpty) return remote;
    final out = Map<String, dynamic>.from(remote);
    for (final field in spec.localOnlyFields) {
      if (local.containsKey(field)) out[field] = local[field];
    }
    return out;
  }

  Map<String, dynamic> _normalizePayload(
    _EntitySpec spec,
    Map<String, dynamic> raw,
  ) {
    final out = <String, dynamic>{};
    for (final f in spec.fields) {
      if (spec.localOnlyFields.contains(f)) continue;
      if (raw.containsKey(f)) out[f] = _dbValue(f, raw[f]);
    }
    if (spec.table == 'attachments') {
      for (final f in const ['blob_uuid', 'thumb_blob_uuid']) {
        final value = out[f];
        if (value == null || value.toString().isEmpty) continue;
        if (!_isValidBlobId(value.toString())) out.remove(f);
      }
    }
    return out;
  }

  static final RegExp _blobIdPattern = RegExp(r'^[A-Za-z0-9_-]{4,100}$');
  static bool _isValidBlobId(String value) => _blobIdPattern.hasMatch(value);

  Object? _dbValue(String field, Object? value) {
    if (field == 'ocr_text_gz' && value is String) {
      try {
        return Uint8List.fromList(base64Decode(value));
      } catch (_) {
        // Corrupt/legacy payload must not abort the whole merge batch.
        return null;
      }
    }
    return value;
  }

  Future<void> _insertRow(
    AppDatabase db,
    _EntitySpec spec,
    Map<String, dynamic> payload,
  ) async {
    final cols = <String>[];
    final vals = <Object?>[];
    for (final f in spec.fields) {
      if (spec.localOnlyFields.contains(f)) continue;
      if (payload.containsKey(f)) {
        cols.add(f);
        vals.add(_dbValue(f, payload[f]));
      }
    }
    if (spec.table == 'attachments') {
      // Device-local attachment state must never be adopted from a remote row:
      // the encrypted blob may not exist on this device yet.
      cols.addAll(const [
        'local_state',
        'is_cached_locally',
        'synced_to_primary',
        'last_accessed_at',
      ]);
      vals.addAll(const ['missing', 0, 0, null]);
    }
    if (cols.isEmpty) return;
    final placeholders = List.filled(cols.length, '?').join(', ');
    await db.customStatement(
      'INSERT OR REPLACE INTO ${spec.table} (${cols.join(', ')}) VALUES ($placeholders)',
      vals,
    );
  }

  Future<void> _updateRow(
    AppDatabase db,
    _EntitySpec spec,
    Map<String, dynamic> merged,
    List<Object?> pkValues,
  ) async {
    final cols = <String>[];
    final vals = <Object?>[];
    for (final f in spec.fields) {
      if (spec.pk.contains(f) || !merged.containsKey(f)) continue;
      cols.add(f);
      vals.add(_dbValue(f, merged[f]));
    }
    if (cols.isEmpty) return;
    final sets = cols.map((c) => '$c = ?').join(', ');
    final where = spec.pk.map((k) => '$k = ?').join(' AND ');
    await db.customStatement('UPDATE ${spec.table} SET $sets WHERE $where', [
      ...vals,
      ...pkValues,
    ]);
  }
}
