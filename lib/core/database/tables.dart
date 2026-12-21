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

@DataClassName('Document')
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
  TextColumn get deadlineMode => text().withDefault(const Constant('calendar'))();
  IntColumn get workdaysCount => integer().nullable()();
  TextColumn get bufferDaysJson => text().withDefault(const Constant('[60,30,7,1]'))();
  TextColumn get statusOverride => text().nullable()();
  TextColumn get recurrenceRule => text().nullable()();
  TextColumn get parentVersionId => text().nullable()();
  RealColumn get estimatedCost => real().nullable()();
  TextColumn get currency => text().withDefault(const Constant('RUB'))();
  TextColumn get physicalLocation => text().nullable()();
  TextColumn get custodyStatus => text().withDefault(const Constant('in_storage'))();
  TextColumn get custodyHolder => text().nullable()();
  IntColumn get custodyGivenAt => integer().nullable()();
  IntColumn get custodyReturnDue => integer().nullable()();
  TextColumn get customFieldsJson => text().withDefault(const Constant('{}'))();
  TextColumn get notes => text().nullable()();
  IntColumn get isInbox => integer().withDefault(const Constant(0))();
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
  TextColumn get actionItemId => text().nullable().references(ActionItems, #id)();
  TextColumn get role => text().withDefault(const Constant('primary'))();
  TextColumn get originalFilename => text()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  IntColumn get pageCount => integer().withDefault(const Constant(1))();
  TextColumn get blobUuid => text()();
  TextColumn get thumbBlobUuid => text().nullable()();
  TextColumn get nonceB64 => text()();
  TextColumn get sha256Hash => text()();
  TextColumn get localState => text().withDefault(const Constant('available'))();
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
  TextColumn get linkedDocumentId => text().nullable().references(Documents, #id)();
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
  TextColumn get lastPulledHlc => text().nullable()();
  TextColumn get lastPushedHlc => text().nullable()();
  IntColumn get lastSyncAt => integer().nullable()();
  IntColumn get isRevoked => integer().withDefault(const Constant(0))();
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
