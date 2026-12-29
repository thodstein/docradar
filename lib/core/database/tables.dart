import 'package:drift/drift.dart';

/// Drift table definitions matching section 10 of the DocRadar specification.
/// The database schema version is versioned in [AppDatabase.migration].

@DataClassName('Workspace')
class Workspaces extends Table {
  @override
  String get tableName => 'workspaces';
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get icon => text().nullable()();
  TextColumn get colorHex => text().nullable()();
  IntColumn get isPrivate => integer().withDefault(const Constant(0))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  TextColumn get fieldHlcsJson => text().withDefault(const Constant('{}'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Hierarchical archive folders (Archive module, schema v3).
@DataClassName('ArchiveFolder')
class ArchiveFolders extends Table {
  @override
  String get tableName => 'archive_folders';
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get parentId =>
      text().nullable().references(ArchiveFolders, #id)();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get icon => text().nullable()();
  TextColumn get colorHex => text().nullable()();
  IntColumn get isPinnedOffline => integer().withDefault(const Constant(0))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Virtual filter folders that evaluate their saved JSON query dynamically.
@DataClassName('SmartFolder')
class SmartFolders extends Table {
  @override
  String get tableName => 'smart_folders';
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  TextColumn get icon => text().nullable()();
  TextColumn get colorHex => text().nullable()();
  TextColumn get filterQueryJson => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Level 1 auto-routing rules (priority ASC, conditions/actions JSON).
@DataClassName('RoutingRule')
class RoutingRules extends Table {
  @override
  String get tableName => 'routing_rules';
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  IntColumn get priority => integer().withDefault(const Constant(100))();
  IntColumn get isEnabled => integer().withDefault(const Constant(1))();
  TextColumn get conditionsJson => text()();
  TextColumn get targetFolderId =>
      text().nullable().references(ArchiveFolders, #id)();
  TextColumn get targetPathTemplate => text().nullable()();
  TextColumn get actionsJson => text().nullable()();
  RealColumn get minConfidence => real().withDefault(const Constant(0.8))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Level 2/3 folder keyword weights and incremental on-device learning.
@DataClassName('FolderClassifierTerm')
class FolderClassifierTerms extends Table {
  @override
  String get tableName => 'folder_classifier_terms';
  TextColumn get folderId =>
      text().references(ArchiveFolders, #id, onDelete: KeyAction.cascade)();
  TextColumn get term => text()();
  RealColumn get manualWeight => real().withDefault(const Constant(0))();
  IntColumn get learnedCount => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text().withDefault(const Constant(''))();
  TextColumn get originDeviceId => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {folderId, term};
}

/// Batch sorting journal used for instant Batch Undo.
@DataClassName('RoutingBatch')
class RoutingBatches extends Table {
  @override
  String get tableName => 'routing_batches';
  TextColumn get id => text()();
  TextColumn get description => text()();
  TextColumn get movesJson => text()();
  IntColumn get isReverted => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class Documents extends Table {
  @override
  String get tableName => 'documents';
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get docType => text()();
  TextColumn get title => text()();
  TextColumn get docNumber => text().nullable()();
  TextColumn get externalNumber => text().nullable()();
  TextColumn get issuer => text().nullable()();
  TextColumn get ownerName => text().nullable()();
  TextColumn get category => text().nullable()();
  IntColumn get issueDate => integer().nullable()();
  IntColumn get dueDate => integer().nullable()();
  IntColumn get leadTimeDays => integer().withDefault(const Constant(0))();
  IntColumn get isPerpetual => integer().withDefault(const Constant(0))();
  TextColumn get deadlineMode =>
      text().withDefault(const Constant('calendar'))();
  IntColumn get workdaysCount => integer().nullable()();
  TextColumn get bufferDaysJson =>
      text().withDefault(const Constant('[60,30,7,1]'))();
  TextColumn get statusOverride => text().nullable()();
  TextColumn get recurrenceRule => text().nullable()();
  TextColumn get parentVersionId => text().nullable()();
  RealColumn get estimatedCost => real().nullable()();
  TextColumn get currency => text().withDefault(const Constant('RUB'))();

  /// Financial calendar fields (Enhancements E4.3). Kept in sync with
  /// [estimatedCost]/[currency] for existing cards.
  RealColumn get costAmount => real().nullable()();
  TextColumn get costCurrency => text().withDefault(const Constant('RUB'))();
  TextColumn get physicalLocation => text().nullable()();
  TextColumn get custodyStatus =>
      text().withDefault(const Constant('in_storage'))();
  TextColumn get custodyHolder => text().nullable()();
  IntColumn get custodyGivenAt => integer().nullable()();
  IntColumn get custodyReturnDue => integer().nullable()();
  TextColumn get customFieldsJson => text().withDefault(const Constant('{}'))();
  TextColumn get notes => text().nullable()();
  IntColumn get isInbox => integer().withDefault(const Constant(0))();
  TextColumn get folderId =>
      text().nullable().references(ArchiveFolders, #id)();
  IntColumn get isArchived => integer().withDefault(const Constant(0))();
  IntColumn get archivedAt => integer().nullable()();
  TextColumn get physicalStatus =>
      text().withDefault(const Constant('unknown'))();
  TextColumn get inventoryCode => text().nullable()();
  IntColumn get asnNumber => integer().nullable()();
  IntColumn get retentionUntil => integer().nullable()();
  IntColumn get isLocked => integer().withDefault(const Constant(0))();
  IntColumn get isPinnedOffline => integer().withDefault(const Constant(0))();
  TextColumn get autoRoutedRuleId => text().nullable()();
  RealColumn get routingConfidence => real().nullable()();
  IntColumn get routingConfirmed => integer().withDefault(const Constant(1))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  TextColumn get fieldHlcsJson => text().withDefault(const Constant('{}'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ActionItem')
class ActionItems extends Table {
  @override
  String get tableName => 'action_items';
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id)();
  TextColumn get itemNumber => text().nullable()();
  TextColumn get description => text()();
  TextColumn get assignee => text().nullable()();
  IntColumn get originalDueDate => integer().nullable()();
  IntColumn get dueDate => integer()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get completedAt => integer().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  TextColumn get fieldHlcsJson => text().withDefault(const Constant('{}'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Attachment')
class Attachments extends Table {
  @override
  String get tableName => 'attachments';
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id)();
  TextColumn get actionItemId =>
      text().nullable().references(ActionItems, #id)();
  TextColumn get role => text().withDefault(const Constant('primary'))();
  TextColumn get parentAttachmentId => text().nullable().references(
    Attachments,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get originalFilename => text()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  IntColumn get pageCount => integer().withDefault(const Constant(1))();
  TextColumn get blobUuid => text()();
  TextColumn get thumbBlobUuid => text().nullable()();
  TextColumn get thumbNonceB64 => text().nullable()();
  TextColumn get nonceB64 => text()();
  TextColumn get sha256Hash => text()();
  TextColumn get localState =>
      text().withDefault(const Constant('available'))();
  IntColumn get isCachedLocally => integer().withDefault(const Constant(1))();
  IntColumn get syncedToPrimary => integer().withDefault(const Constant(0))();
  IntColumn get lastAccessedAt => integer().nullable()();
  TextColumn get ocrStatus => text().withDefault(const Constant('pending'))();
  IntColumn get ocrQualityScore => integer().nullable()();
  BlobColumn get ocrTextGz => blob().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Tag')
class Tags extends Table {
  @override
  String get tableName => 'tags';
  TextColumn get id => text()();
  TextColumn get name => text().unique()();
  TextColumn get colorHex => text().nullable()();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('DocumentTag')
class DocumentTags extends Table {
  @override
  String get tableName => 'document_tags';
  TextColumn get documentId => text().references(Documents, #id)();
  TextColumn get tagId => text().references(Tags, #id)();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();

  @override
  Set<Column> get primaryKey => {documentId, tagId};
}

@DataClassName('DocumentLink')
class DocumentLinks extends Table {
  @override
  String get tableName => 'document_links';
  TextColumn get id => text()();
  TextColumn get sourceDocId => text().references(Documents, #id)();
  TextColumn get targetDocId => text().references(Documents, #id)();
  TextColumn get linkType => text()();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Dossier')
class Dossiers extends Table {
  @override
  String get tableName => 'dossiers';
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get ownerFilter => text().nullable()();
  IntColumn get isPinned => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  TextColumn get fieldHlcsJson => text().withDefault(const Constant('{}'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('DossierRequirement')
class DossierRequirements extends Table {
  @override
  String get tableName => 'dossier_requirements';
  TextColumn get id => text()();
  TextColumn get dossierId => text().references(Dossiers, #id)();
  TextColumn get title => text()();
  TextColumn get linkedDocumentId =>
      text().nullable().references(Documents, #id)();
  TextColumn get autoMatchRuleJson => text().nullable()();
  IntColumn get isMandatory => integer().withDefault(const Constant(1))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('AuditEntry')
class AuditEntries extends Table {
  @override
  String get tableName => 'audit_log';
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id)();
  TextColumn get actionItemId => text().nullable()();
  TextColumn get eventType => text()();
  TextColumn get payloadJson => text().withDefault(const Constant('{}'))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SavedPreset')
class SavedPresets extends Table {
  @override
  String get tableName => 'saved_presets';
  TextColumn get id => text()();
  TextColumn get presetType => text()();
  TextColumn get name => text()();
  TextColumn get configJson => text()();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  TextColumn get hlcUpdatedAt => text()();
  TextColumn get originDeviceId => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PairedDevice')
class PairedDevices extends Table {
  @override
  String get tableName => 'paired_devices';
  TextColumn get deviceId => text()();
  TextColumn get deviceName => text()();
  TextColumn get platform => text()();
  TextColumn get certFingerprintSha256 => text()();
  TextColumn get lastKnownIp => text().nullable()();
  IntColumn get lastKnownPort => integer().nullable()();
  TextColumn get macAddress => text().nullable()();
  TextColumn get lastPulledHlc => text().nullable()();
  TextColumn get lastPushedHlc => text().nullable()();
  IntColumn get lastSyncAt => integer().nullable()();
  IntColumn get isRevoked => integer().withDefault(const Constant(0))();
  TextColumn get deviceRole =>
      text().withDefault(const Constant('primary_vault'))();
  TextColumn get vpnHost => text().nullable()();
  IntColumn get vpnPort => integer().withDefault(const Constant(47821))();
  IntColumn get fallbackMirrorEnabled =>
      integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {deviceId};
}

@DataClassName('SyncChange')
class SyncChangelogs extends Table {
  @override
  String get tableName => 'sync_changelog';
  IntColumn get seqId => integer().autoIncrement()();
  TextColumn get hlcTs => text().unique()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  TextColumn get originDeviceId => text()();
}

@DataClassName('SyncBlobTask')
class SyncBlobQueues extends Table {
  @override
  String get tableName => 'sync_blob_queue';
  TextColumn get blobUuid => text()();
  TextColumn get direction => text()();
  TextColumn get targetDeviceId => text().nullable()();
  IntColumn get totalBytes => integer()();
  IntColumn get transferredBytes => integer().withDefault(const Constant(0))();
  IntColumn get priority => integer().withDefault(const Constant(10))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('queued'))();
  TextColumn get lastError => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {blobUuid, direction};
}

@DataClassName('SyncConflict')
class SyncConflicts extends Table {
  @override
  String get tableName => 'sync_conflicts';
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get fieldName => text()();
  TextColumn get localValueJson => text().nullable()();
  TextColumn get remoteValueJson => text().nullable()();
  TextColumn get remoteDeviceName => text().nullable()();
  IntColumn get resolved => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Web access sessions issued by the embedded shelf server (E2.3/W2).
@DataClassName('WebSession')
class WebSessions extends Table {
  @override
  String get tableName => 'web_sessions';
  TextColumn get id => text()();
  IntColumn get createdAt => integer()();
  IntColumn get lastSeenAt => integer()();
  TextColumn get clientIp => text().withDefault(const Constant(''))();
  TextColumn get userAgent => text().withDefault(const Constant(''))();
  IntColumn get isRevoked => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Autonomous PC power scheduling configuration (TZ v2.0 §7.1).
@DataClassName('PowerScheduleRow')
class PowerSchedules extends Table {
  @override
  String get tableName => 'power_schedules';
  TextColumn get id => text()();
  TextColumn get triggerMode => text()();
  TextColumn get cronOrTimeExpression => text()();
  IntColumn get activeDurationMinutes =>
      integer().withDefault(const Constant(60))();
  TextColumn get completionPolicy =>
      text().withDefault(const Constant('WAIT_TASKS_WITH_CAP'))();
  TextColumn get targetPowerState =>
      text().withDefault(const Constant('hibernate'))();
  IntColumn get startWebTunnel => integer().withDefault(const Constant(1))();
  IntColumn get startTgBridge => integer().withDefault(const Constant(1))();
  IntColumn get isEnabled => integer().withDefault(const Constant(1))();
  IntColumn get createdAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Audit log of autonomous power wake/sleep/guard events (TZ v2.0 §7.1).
@DataClassName('PowerEventRow')
class PowerEventsLogs extends Table {
  @override
  String get tableName => 'power_events_log';
  TextColumn get id => text()();
  TextColumn get scheduleId => text().nullable().references(
    PowerSchedules,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get eventType => text()();
  TextColumn get detailsJson => text().nullable()();
  IntColumn get timestampUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Asynchronous encrypted queue for Telegram E2EE bridge (TZ v2.0 §7.1).
@DataClassName('TgBridgeQueueRow')
class TgBridgeQueues extends Table {
  @override
  String get tableName => 'tg_bridge_queue';
  TextColumn get id => text()();
  TextColumn get topicType => text()();
  BlobColumn get payloadCipherBlob => blob()();
  TextColumn get payloadBlake3Hash => text()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('PENDING'))();
  IntColumn get createdAtUtc => integer()();
  IntColumn get updatedAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Registry of cloud/local/Telegram AI inference providers (TZ v2.0 §7.1).
@DataClassName('AiProviderRow')
class AiProviders extends Table {
  @override
  String get tableName => 'ai_providers';
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get providerType => text()();
  TextColumn get endpointOrBotUsername => text()();
  TextColumn get modelId => text()();
  BlobColumn get encryptedApiKeyBlob => blob().nullable()();
  IntColumn get supportsVision => integer().withDefault(const Constant(0))();
  IntColumn get allowRedactedCloud =>
      integer().withDefault(const Constant(0))();
  IntColumn get priorityOrder => integer().withDefault(const Constant(100))();
  IntColumn get isEnabled => integer().withDefault(const Constant(1))();
  IntColumn get createdAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Per-folder / per-document AI Privacy Gate rules (TZ v2.0 §7.1).
@DataClassName('AiPrivacyRuleRow')
class AiPrivacyRules extends Table {
  @override
  String get tableName => 'ai_privacy_rules';
  TextColumn get id => text()();
  TextColumn get scopeType => text()();
  TextColumn get scopeId => text()();
  TextColumn get aiPrivacyTier =>
      text().withDefault(const Constant('AIRGAPPED_LOCAL_ONLY'))();
  TextColumn get customRedactionTermsJson => text().nullable()();
  IntColumn get updatedAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Structured AI insights extracted by Smart Inspector (TZ v2.0 §7.1).
@DataClassName('AiDocumentInsightRow')
class AiDocumentInsights extends Table {
  @override
  String get tableName => 'ai_document_insights';
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get summaryRu => text()();
  TextColumn get extractedDeadlinesJson => text()();
  TextColumn get extractedRisksJson => text()();
  TextColumn get suggestedFolderId => text().nullable()();
  TextColumn get providerId =>
      text().references(AiProviders, #id, onDelete: KeyAction.restrict)();
  IntColumn get createdAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {documentId};
}

/// Persistent local RAG chat sessions (TZ v2.0 §7.1).
@DataClassName('AiRagSessionRow')
class AiRagSessions extends Table {
  @override
  String get tableName => 'ai_rag_sessions';
  TextColumn get id => text()();
  TextColumn get title => text()();
  IntColumn get createdAtUtc => integer()();
  IntColumn get updatedAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Messages belonging to persistent RAG chat sessions (TZ v2.0 §7.1).
@DataClassName('AiRagMessageRow')
class AiRagMessages extends Table {
  @override
  String get tableName => 'ai_rag_messages';
  TextColumn get id => text()();
  TextColumn get sessionId =>
      text().references(AiRagSessions, #id, onDelete: KeyAction.cascade)();
  TextColumn get senderRole => text()();
  TextColumn get contentText => text()();
  TextColumn get citedDocPagesJson => text().nullable()();
  IntColumn get tokensUsed => integer().withDefault(const Constant(0))();
  IntColumn get createdAtUtc => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
